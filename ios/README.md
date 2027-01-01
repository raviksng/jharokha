# Jharokha for iPhone

Open [Jharokha.xcodeproj](Jharokha.xcodeproj) in Xcode. Choose the Jharokha scheme and an iOS 18 or newer simulator. In Debug, **Explore sample library** uses synthetic examples without account setup or live delivery. Run Product → Test to check room rules, encrypted inbox integrity, search and lock behavior. If you edit project.yml, regenerate the project with XcodeGen.

## Configure your own phone

1. Select your signing team for Jharokha and JharokhaShare. Register a unique app bundle ID, its .share extension and the same App Group for both targets, named group. followed by the app bundle ID. Enable a device passcode.
2. Register an iOS OAuth client for the exact app bundle ID in [Google Cloud](https://console.cloud.google.com/). Configure consent, enable Google Photos Picker and Library APIs and allow the owner and separate frame account as test users during development.
3. Create a local, ignored file at Config/Local.xcconfig with the following settings. Replace the placeholders with your values. Keep the file out of Git. No client secret belongs in the app.

```xcconfig
JHAROKHA_BUNDLE = com.example.jharokha
OWNER_EMAIL = owner@example.com
GOOGLE_CLIENT_ID = YOUR_ID.apps.googleusercontent.com
GOOGLE_REVERSED_ID = com.googleusercontent.apps.YOUR_ID
```

4. Run on a signed phone. Sign in with the owner account and authenticate on the device. Test background locking and unlocking before adding sensitive photos. Preserve originals elsewhere. Removing the passcode or losing the local key can make the encrypted vault inaccessible.

## Find and review

Choose Apple Photos, share images to Jharokha from another app after initial setup, or pick items in [Google Photos Picker](https://developers.google.com/photos/picker/guides/get-started-picker) and return to import the selection. This grants access to selected photos. The phone uses local tags, dates and Vision labels. Mac models and face groups stay on the Mac. Voice input needs on-device speech support and permission. Typed search works independently.

Living Room and Both require guest approval. Bedroom allows private photos. None clears a pending choice. Pass leaves it unchanged. Changing a choice cannot recall a delivered photo.

## Delivery

- For [Google Photos Auto-Add](https://help.auraframes.com/hc/en-us/articles/360000324187-Using-Google-Photos-with-Aura), authorize a separate frame account and connect the matching room album in Aura. Only guest-approved photos are eligible.
- For direct handoff, confirm joint review for private photos and choose Aura and the intended room in the share sheet. The app cannot restrict the system sheet to Aura or verify the room you choose. Cancel if the correct destination is unavailable.
- For [Aura email](https://help.auraframes.com/hc/en-us/articles/4410731762839-How-to-Send-Photos-via-Email-to-Your-Aura-Frame), check the sender and frame address before sending one guest-approved photo. A copy may remain in Sent.
- For TV playback, select an AirPlay receiver for the guest-approved slideshow.

Google, mail, AirPlay and Aura may expose photos to other people with access to that account or device. No paid AI service is involved. Physical-device authentication, live Google consent, frame delivery and TV playback still need verification.
