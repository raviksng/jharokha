"""On-device index builder. Emits aggregate progress only."""

import os
import sys

import numpy as np
from PIL import Image

from ..config import ROOT
from ..review.library import current, personal

SIG = ROOT / "models/google/siglip2-so400m-patch14-384"
FACE = ROOT / "models/immich-app/buffalo_l"
VLM = ROOT / "models/mlx-community/Qwen2.5-VL-7B-Instruct-4bit"


def offline():
    os.environ.update(
        HF_HUB_OFFLINE="1",
        TRANSFORMERS_OFFLINE="1",
        HF_HUB_DISABLE_TELEMETRY="1",
        DO_NOT_TRACK="1",
        TOKENIZERS_PARALLELISM="false",
        PYTORCH_ENABLE_MPS_FALLBACK="1",
    )


def unit(x):
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1e-8)


def atomic(path, **kw):
    tmp = path.with_suffix(".tmp")
    with tmp.open("wb") as f:
        np.savez(f, **kw)
    tmp.replace(path)


def detect():
    import cv2
    import onnxruntime as ort

    ort.disable_telemetry_events()
    opt = ort.SessionOptions()
    opt.intra_op_num_threads = 3

    def session(name):
        return ort.InferenceSession(
            str(FACE / name / "model.onnx"),
            sess_options=opt,
            providers=["CPUExecutionProvider"],
        )

    detector, encoder = session("detection"), session("recognition")
    template = np.array(
        [
            [38.2946, 51.6963],
            [73.5318, 51.5014],
            [56.0252, 71.7366],
            [41.5493, 92.3655],
            [70.7299, 92.2041],
        ],
        dtype=np.float32,
    )

    def process(path):
        im = cv2.imread(str(path))
        h, w = im.shape[:2]
        scale = 640 / max(h, w)
        canvas = np.zeros((640, 640, 3), dtype=np.uint8)
        nw, nh = max(1, int(w * scale)), max(1, int(h * scale))
        canvas[:nh, :nw] = cv2.resize(im, (nw, nh))
        x = cv2.dnn.blobFromImage(
            canvas, 1 / 128.0, (640, 640), (127.5,) * 3, swapRB=True
        )
        out = detector.run(None, {"input.1": x})
        boxes, scores, points = [], [], []
        for i, stride in enumerate((8, 16, 32)):
            level = 640 // stride
            for j in np.flatnonzero(out[i].ravel() > 0.60):
                origin = np.array([(j // 2) % level, (j // 2) // level]) * stride
                a, b, c, d = out[i + 3][j] * stride
                u, v = origin
                rect = [
                    (u - a) / scale,
                    (v - b) / scale,
                    (a + c) / scale,
                    (b + d) / scale,
                ]
                if min(rect[2:]) < 40:
                    continue
                boxes.append([int(k) for k in rect])
                scores.append(float(out[i][j, 0]))
                points.append(
                    ((origin + out[i + 6][j].reshape(5, 2) * stride) / scale).astype(
                        np.float32
                    )
                )
        for j in np.asarray(
            cv2.dnn.NMSBoxes(boxes, scores, 0.6, 0.4), dtype=int
        ).ravel()[:32]:
            m, _ = cv2.estimateAffinePartial2D(points[j], template, method=cv2.LMEDS)
            if m is None:
                continue
            aligned = cv2.warpAffine(im, m, (112, 112))
            inp = cv2.dnn.blobFromImage(
                aligned, 1 / 127.5, (112, 112), (127.5,) * 3, swapRB=True
            )
            vec = unit(encoder.run(None, {"input.1": inp})[0][0])
            yield boxes[j], scores[j], vec

    return process


def faces(folder, ids):
    process = detect()
    keys, boxes, confidence, vectors = [], [], [], []
    for i, key in enumerate(ids, 1):
        for box, score, vec in process(folder / (key + ".jpg")):
            keys.append(key)
            boxes.append(box)
            confidence.append(score)
            vectors.append(vec)
        if i % 100 == 0:
            print("Indexed photos", i, flush=True)
    atomic(
        folder / "faces-v1.npz",
        keys=keys,
        boxes=boxes,
        confidence=confidence,
        vectors=np.asarray(vectors, dtype="f").reshape(-1, 512),
        ids=ids,
    )
    print("Face detections", len(keys), "in", len(set(keys)), "photos", flush=True)


def siglip():
    offline()
    import torch
    from transformers import SiglipModel

    device = "mps" if torch.backends.mps.is_available() else "cpu"
    model = (
        SiglipModel.from_pretrained(
            str(SIG),
            local_files_only=True,
            dtype=torch.float16 if device == "mps" else torch.float32,
            attn_implementation="eager",
        )
        .eval()
        .to(device)
    )
    return model, device


def images(folder, ids):
    model, device = siglip()
    import torch

    results = []
    path = folder / "images-v1.npz"
    if path.is_file():
        with np.load(path, allow_pickle=False) as d:
            if list(d["ids"]) == ids[: len(d["ids"])]:
                results = list(d["vectors"])
    with torch.inference_mode():
        for i in range(len(results), len(ids), 8):
            batch = []
            for key in ids[i : i + 8]:
                with Image.open(folder / (key + ".jpg")) as im:
                    batch.append(
                        np.asarray(
                            im.convert("RGB").resize(
                                (384, 384), Image.Resampling.BILINEAR
                            ),
                            dtype="f",
                        )
                    )
            x = (
                torch.from_numpy(np.stack(batch))
                .permute(0, 3, 1, 2)
                .contiguous()
                .to(device, dtype=model.dtype)
            )
            vec = (
                model.get_image_features(pixel_values=x / 127.5 - 1)
                .float()
                .cpu()
                .numpy()
            )
            if not np.isfinite(vec).all():
                raise ValueError("Invalid embeddings")
            results.extend(unit(vec))
            if i % 32 == 0 or len(results) == len(ids):
                atomic(
                    path,
                    ids=ids[: len(results)],
                    vectors=np.asarray(results, dtype="f"),
                )
                print("Semantic index", len(results), device, flush=True)


if __name__ == "__main__":
    os.umask(0o077)
    offline()
    folder = current(ROOT)
    ids = [p["id"] for p in personal(folder)]
    {"faces": faces, "images": images}[sys.argv[1]](folder, ids)
