import Foundation
import Photos
import Vision
import ImageIO
import CryptoKit
import UniformTypeIdentifiers

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var x = state
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        return x ^ (x >> 31)
    }
}
struct Result: Codable {
    let id: String
    let date: String
    let faces: Int
    let words: Int
    let quality: Int
    let utility: Bool
}
func digest(_ data: Data) -> String {
    SHA256.hash(data:data).map {String(format:"%02x",$0)}.joined()
}
func analyze(_ bytes: Data, _ date: String, _ folder: URL?) throws -> Result? {
    guard let source = CGImageSourceCreateWithData(bytes as CFData,nil),
        let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:1800
        ] as CFDictionary) else { return nil }
    let faces = VNDetectFaceRectanglesRequest()
    let text = VNRecognizeTextRequest()
    text.recognitionLevel = .fast
    text.usesLanguageCorrection = false
    let aesthetics = VNCalculateImageAestheticsScoresRequest()
    try VNImageRequestHandler(cgImage:image,options:[:]).perform([faces,text,aesthetics])
    guard let score = aesthetics.results?.first, let found = faces.results, let lines = text.results else {return nil}
    let words = lines.reduce(0) { n,line in
        n + (line.topCandidates(1).first?.string.split(whereSeparator: { $0.isWhitespace }).count ?? 0)
    }
    let data = NSMutableData()
    guard let dst = CGImageDestinationCreateWithData(data,UTType.jpeg.identifier as CFString,1,nil) else {return nil}
    CGImageDestinationAddImage(dst,image,[kCGImageDestinationLossyCompressionQuality:0.90] as CFDictionary)
    guard CGImageDestinationFinalize(dst) else {return nil}
    let id = digest(data as Data)
    if let folder {
        let out = folder.appendingPathComponent(id+".jpg")
        if !FileManager.default.fileExists(atPath:out.path) {
            try (data as Data).write(to:out,options:.withoutOverwriting)
        }
    }
    return Result(id:id,date:date,faces:found.count,words:words,quality:Int(((score.overallScore+1)*50).rounded()),utility:score.isUtility)
}
func status(_ line:String) {
    print(line)
    fflush(stdout)
}
let args = CommandLine.arguments
if args.count == 2 && args[1] == "demo" {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("JharokhaPreview/preview")
    let urls = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil).filter{$0.pathExtension == "jpg"}
    var table = [String:Result]()
    for url in urls {
        try autoreleasepool {
            let data = try Data(contentsOf:url)
            guard digest(data) == url.deletingPathExtension().lastPathComponent else {return}
            table[digest(data)] = try analyze(data,"",nil)
        }
    }
    try JSONEncoder().encode(table).write(to:dir.appendingPathComponent("vision.json"),options:.atomic)
    status("Synthetic scenes analyzed: \(table.count)")
    exit(table.isEmpty ? 1 : 0)
}
enum Input {
    case asset(PHAsset)
    case file(URL)
    func bytes() -> Data? {
        switch self {
        case .file(let url): return try? Data(contentsOf:url,options:.mappedIfSafe)
        case .asset(let asset):
            let opts=PHImageRequestOptions()
            opts.isSynchronous=true
            opts.isNetworkAccessAllowed=false
            opts.deliveryMode = .highQualityFormat
            var data: Data?
            PHImageManager.default().requestImageDataAndOrientation(for:asset,options:opts) { bytes,_,_,_ in data=bytes }
            return data
        }
    }
}
guard args.count >= 2, ["photos","folder","collection"].contains(args[1]) else {exit(2)}
umask(0o077)
let root=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("JharokhaPreview",isDirectory:true)
let fm=FileManager.default
guard root.resolvingSymlinksInPath()==root, let attr=try? fm.attributesOfItem(atPath:root.path),
    (attr[.posixPermissions] as? NSNumber)?.intValue == 0o700 else {status("Private root required");exit(1)}
let formatter=DateFormatter()
formatter.locale=Locale(identifier:"en_US_POSIX")
formatter.dateFormat="yyyy-MM-dd"
let now=Date(), cal=Calendar(identifier:.gregorian)
let start=cal.date(byAdding:.month,value:-47,to:cal.dateInterval(of:.month,for:now)!.start)!
var pool=[String:[(Input,String)]]()
func add(_ input:Input,_ dt:Date) {
    guard args[1]=="collection" || (dt>=start && dt<=now) else {return}
    let day=formatter.string(from:dt)
    pool[String(day.prefix(7)),default:[]].append((input,day))
}
if args[1]=="photos" {
    let sem=DispatchSemaphore(value:0)
    PHPhotoLibrary.requestAuthorization(for:.readWrite) { _ in sem.signal() }
    guard sem.wait(timeout:.now()+120) == .success else {status("Photos consent pending");exit(3)}
    let permission=PHPhotoLibrary.authorizationStatus(for:.readWrite)
    guard permission == .authorized || permission == .limited else {status("Photos permission unavailable");exit(3)}
    let options=PHFetchOptions()
    options.includeHiddenAssets=false
    options.includeAssetSourceTypes=[.typeUserLibrary]
    let assets=PHAsset.fetchAssets(with:.image,options:options)
    status("Library images: \(assets.count); limited permission: \(permission == .limited)")
    for i in 0..<assets.count {
        let a=assets.object(at:i)
        if !a.isHidden, let date=a.creationDate {add(.asset(a),date)}
    }
} else {
    guard args.count==3 else {exit(2)}
    let input=URL(fileURLWithPath:args[2],isDirectory:true)
    let exif=DateFormatter()
    exif.locale=formatter.locale
    exif.dateFormat="yyyy:MM:dd HH:mm:ss"
    guard let files=fm.enumerator(at:input,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) else {exit(3)}
    for case let url as URL in files {
        autoreleasepool {
            guard ["jpg","jpeg","png","heic","heif","webp","tiff"].contains(url.pathExtension.lowercased()),
                  let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                  info.isRegularFile==true,info.isSymbolicLink==false else {return}
            for suffix in [".supplemental-metadata.json",".json"] {
                let side=URL(fileURLWithPath:url.path+suffix)
                if let attrs=try? side.resourceValues(forKeys:[.isSymbolicLinkKey,.fileSizeKey,.isRegularFileKey]),
                   attrs.isSymbolicLink==false,attrs.isRegularFile==true,(attrs.fileSize ?? Int.max)<1024*1024,
                   let bytes=try? Data(contentsOf:side),
                   let meta=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                   let taken=meta["photoTakenTime"] as? [String:Any],let str=taken["timestamp"] as? String,
                   let stamp=Double(str),stamp.isFinite {
                    add(.file(url),Date(timeIntervalSince1970:stamp));return
                }
            }
            if let source=CGImageSourceCreateWithURL(url as CFURL,nil),
               let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
               let tags=props[kCGImagePropertyExifDictionary] as? [CFString:Any],
               let date=tags[kCGImagePropertyExifDateTimeOriginal] as? String,let dt=exif.date(from:date) {
                add(.file(url),dt)
            } else if args[1]=="collection" {
                pool["unknown",default:[]].append((.file(url),""))
            }
        }
    }
}
let seed=UInt64.random(in:0...UInt64.max)
var random=Seeded(state:seed)
var months=pool.keys.sorted()
for key in months {pool[key]!.shuffle(using:&random)}
status("Eligible assets: \(pool.values.reduce(0){$0+$1.count}); months: \(months.count)")
guard !months.isEmpty else {exit(4)}
let run=UUID().uuidString
let folder=root.appendingPathComponent(run)
try fm.createDirectory(at:folder,withIntermediateDirectories:false)
var seen=Set<String>(), rows=[Result](), failures=0
while !months.isEmpty && rows.count<500 {
    months.shuffle(using:&random)
    for month in months where rows.count<500 {
        autoreleasepool {
            while let (input,day)=pool[month]?.popLast() {
                let row:Result?=autoreleasepool {
                    guard let data=input.bytes(),seen.insert(digest(data)).inserted else {return nil}
                    return try? analyze(data,day,folder)
                }
                guard let row,!rows.contains(where:{$0.id==row.id}) else {failures+=1;continue}
                rows.append(row)
                if rows.count%25==0 {status("Analyzed: \(rows.count)")}
                break
            }
        }
    }
    months.removeAll{pool[$0]?.isEmpty != false}
}
status("Completed: \(rows.count); skipped or duplicates: \(failures)")
guard !rows.isEmpty else {exit(4)}
try JSONEncoder().encode(rows).write(to:folder.appendingPathComponent("results.json"),options:.atomic)
try String(seed).write(to:folder.appendingPathComponent("seed"),atomically:true,encoding:.utf8)
try run.write(to:root.appendingPathComponent("current"),atomically:true,encoding:.utf8)
