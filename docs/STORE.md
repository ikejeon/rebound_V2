# Store listing and privacy answers

Drafts for the owner to approve. Each statement matches what the app does today; check them again before each submission.

## Listing

| Field | Text |
|---|---|
| Name | Rebound: Ingredient Checker |
| Subtitle (iOS, 30) | Know what's in your skincare |
| Short description (Android, 80) | Photograph an ingredient list and see at once if it has anything you avoid. |
| Keywords (iOS, 100) | skincare,ingredients,scanner,INCI,fragrance free,paraben free,sensitive skin,cosmetics,label,beauty |
| Category | Lifestyle (not Medical or Health & Fitness, which the app does not claim to be) |

Description:

> Standing in the shop with a label you can't read? Photograph the ingredient list, and Rebound tells you if it has anything you avoid.
>
> **Your list, not ours.** Add fragrance, parabens, sulfates, silicones, retinol or any other ingredient. Rebound recognizes almost 30,000 ingredient names, including the different ways that labels write them.
>
> **Clear answers.** See which ingredient was found, what couldn't be checked, and why. If a name isn't recognized, Rebound says so instead of guessing.
>
> **What the ingredients do.** Ask for an explanation in plain words. AI writes it from published sources, and every fact links to where it comes from.
>
> **Save and compare.** Keep results on your phone, open them without a connection, and see what two products share.
>
> **No made-up scores.** An ingredient list doesn't show amounts, so Rebound doesn't rate products or predict how your skin will react.
>
> No account, no ads. Photos never leave your phone. Your profile and saved products are stored there too. Checking a label sends its text and your profile to Rebound, which doesn't keep them.
>
> Rebound doesn't give medical advice. If you have an allergy or a skin condition, check the product itself and ask a doctor or pharmacist.

Do not claim that the app finds products that are safe, hypoallergenic, suited to someone, or approved by dermatologists. Leave out "beta" and "test" from the public listing: Apple rejects them.

## Pictures

They are in `mobile/store`, numbered in the order to upload them. They show the real screens with real answers about invented products; never use another brand's name or packaging.

| Folder | Where it goes |
|---|---|
| `iphone-6.9` | App Store, 6.9-inch iPhone. Apple scales them down for smaller phones. |
| `ipad-13` | App Store, 13-inch iPad. Apple requires these as long as the app runs on iPad. |
| `android-phone` | Google Play, phone screenshots |
| `google-play` | Google Play, app icon and feature graphic |

After changing a screen, draw them again: start the "Store pictures" workflow on GitHub, whose Mac has Apple's font, and put its artifact in `mobile/store`. `mobile/store/render.sh` does the same on your own computer. If the API's answers changed, first run `mobile/store/answers.py` against a local API.

The home screen says "Beta", so no picture shows it. Remove that before the public release.

## Apple privacy label

Tracking: no. All uses: app functionality. The same answers are in `mobile/ios/Runner/PrivacyInfo.xcprivacy`.

| Data | Linked to the user | Why it counts as collected |
|---|---|---|
| Health | No | The skin profile goes to DeepSeek with a request for an explanation, and DeepSeek may keep it. |
| Other user content | No | The same applies to the ingredient list. |
| User ID | Yes | The invitation key has a usage record on the server. Remove this once keys are no longer needed. |
| Device ID, other diagnostic data | No | Google's ML Kit sends technical data; its purpose is analytics. |

## Google Data safety

| Data | Collected | Shared | Purpose | Optional |
|---|---|---|---|---|
| Health info (skin profile) | Yes | With DeepSeek, at the user's request | App functionality | Yes |
| Other user-generated content (ingredient list) | Yes | With DeepSeek and Tavily, at the user's request | App functionality | No |
| User IDs (invitation key) | Yes | No | App functionality, security | No |
| Diagnostics, device or other IDs (ML Kit) | Yes | No | Analytics | No |

Data is encrypted in transit. Users can delete local data in the app, and can ask for the rest by email.

## Review notes for Apple and Google

- Give the reviewers their own invitation key, and revoke it afterwards.
- "The app needs no account. Enter the key, then press Try an example or paste any ingredient list. The camera is used only to photograph labels and scan barcodes. AI explanations are optional, and the screen names the companies that receive data before the user asks for one."
- Encryption: `Info.plist` tells Apple that the app uses only exempt encryption (`ITSAppUsesNonExemptEncryption` is `NO`), so that it doesn't ask at every upload. The app encrypts nothing but its connections, with standard HTTPS. That HTTPS is built into Flutter and isn't Apple's own, so [Apple asks for a French encryption declaration](https://developer.apple.com/help/app-store-connect/manage-app-information/determine-and-upload-app-encryption-documentation) before the app is offered in France; leave France out until then. The US government may also expect [a yearly report](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations).
- Age rating: no objectionable content. Answer yes to AI-generated content where asked.
