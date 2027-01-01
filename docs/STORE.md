# Store listing and privacy answers

Drafts for the owner to approve. Each statement matches what the app does today; check them again before each submission. Only the owner can fill in the parts in [brackets].

## Listing

| Field | Text |
|---|---|
| Name (30) | Rebound: Ingredient Checker |
| Subtitle (iOS, 30) | Know what's in your skincare |
| Short description (Android, 80) | Photograph an ingredient list and check it for the ingredients you avoid. |
| Keywords (iOS, 100) | skincare,ingredients,scanner,fragrance free,paraben free,sensitive skin,cosmetics,label,beauty,avoid |
| Category | Lifestyle (not Medical or Health & Fitness, which the app does not claim to be) |
| Support URL (Apple, required) | [public page with your contact details]. An email address alone isn't enough for this field. |
| Contact email (Google, required) | [support address] |
| Copyright (Apple, required) | [year and owner of the app, such as "2027 Example, Inc."]. Apple adds the © itself. |
| Privacy policy (both, required) | [address of the published `PRIVACY.md`] |

Description, which Apple shows as plain text without the bold:

> Standing in the shop with a label you can't read? Photograph the ingredient list, and Rebound looks for the ingredients you avoid. Cameras misread small print, so you compare the list with the package before you get a result.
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
> No account, no ads. Photos are read on your phone, unless you turn on reading them with AI. Your profile and saved products are stored there too. Checking a label sends its text and your profile to Rebound, which doesn't keep them.
>
> Rebound doesn't give medical advice. If you have an allergy or a skin condition, check the product itself and ask a doctor or pharmacist.

Do not promise that the app finds every avoided ingredient: in the photo tests, 22% of the avoided ingredients that were on a label raised no warning when the phone read it, and 5% when AI did (`OPERATIONS.md`). Do not claim that it finds products that are safe, hypoallergenic, suited to someone, or approved by dermatologists. Leave out "beta" and "test" from the public listing: Apple rejects them.

## Pictures

They are in `mobile/store`, numbered in the order to upload them. They show the real screens with real answers about invented products; never use another brand's name or packaging. The explanation in the third picture is put together from sentences that DeepSeek wrote in the tests; in one, "It is" became "Beeswax is". On 2026-12-25 an AI agent compared each of them with its source, the abstract of PubMed [31840548](https://pubmed.ncbi.nlm.nih.gov/31840548/), [30378232](https://pubmed.ncbi.nlm.nih.gov/30378232/), [34596890](https://pubmed.ncbi.nlm.nih.gov/34596890/) or [36999457](https://pubmed.ncbi.nlm.nih.gov/36999457/). Read them yourself before you upload the picture. If you show another explanation, check it the same way and choose none that speaks of safety, treatment or a drug's effect.

| Folder | Where it goes |
|---|---|
| `iphone-6.9` | App Store, 6.9-inch iPhone. Apple scales them down for smaller phones. |
| `ipad-13` | App Store, 13-inch iPad. Apple requires these as long as the app runs on iPad. |
| `android-phone` | Google Play, phone screenshots |
| `google-play` | Google Play, app icon and feature graphic |

After changing a screen, draw them again: start the "Store pictures" workflow on GitHub, whose Mac has Apple's font, and put its artifact in `mobile/store`. `mobile/store/render.sh` does the same on your own computer, but only a Mac gives the iPhone and iPad pictures the right font. The first and third picture were last drawn on Linux, so run the workflow once before you upload anything. If the API's answers changed, first run `mobile/store/answers.py` against a local API.

The home screen says "Beta", so no picture shows it. Remove that before the public release.

## Apple privacy label

Tracking: no.

| Data | Purpose | Linked to the user | Why it counts as collected |
|---|---|---|---|
| Health | App functionality | No | The skin profile goes to DeepSeek with a request for an explanation, and DeepSeek may keep it. |
| Other user content | App functionality, analytics | No | The ingredients also go to DeepSeek, and their names to Tavily. ML Kit declares this type too, with both purposes. |
| Photos or videos | App functionality | No | With "Read photos with AI" on, the photo of a label goes to Anthropic, which can keep it for 30 days or longer. Leave this row out if the service won't offer it (`PHOTO_AI_ENABLED`). |
| User ID | App functionality | Yes | The invitation key has a usage record on the server. Remove this once keys are no longer needed. |
| Device ID | App functionality, analytics | No | ML Kit |
| Performance data | App functionality, analytics | No | ML Kit |
| Product interaction | App functionality, analytics | No | ML Kit |
| Other data types | App functionality, analytics | No | ML Kit |
| Other diagnostic data | Analytics | No | ML Kit |

ML Kit is Google's text reader. Its rows repeat what its own privacy manifest declares (MLKitCommon 14.0.0 and MLKitTextRecognitionCommon 6.0.0, read on 2026-12-25), although Google says that it receives neither the photos nor their text. `mobile/ios/Runner/PrivacyInfo.xcprivacy` declares only what Rebound itself collects: the first four rows, for app functionality. Xcode combines the manifests of a build in one report (archive the app, then choose Generate Privacy Report for it in the Organizer); compare it with this table when ML Kit changes.

## Google Data safety

| Data | Collected | Shared | Purpose | Optional |
|---|---|---|---|---|
| Health info (skin profile) | Yes | With DeepSeek, at the user's request | App functionality | Yes |
| Other user-generated content (label text, names given to products) | Yes | Ingredient names with DeepSeek and Tavily, at the user's request | App functionality | No |
| Photos (of labels) | Yes | With Anthropic, if the user turns that on | App functionality | Yes |
| User IDs (invitation key) | Yes | No | App functionality, security | No |
| Diagnostics, device or other IDs (ML Kit) | Yes | No | Analytics | No |

Data is encrypted in transit. Users can delete their profile, saved products and unfinished lists in the app. For the usage record of an invitation key, they can write to [support address]; `OPERATIONS.md` says how to delete it.

## Other forms in Google Play

| Form | Answer |
|---|---|
| Health apps | [Decide before the first test: "Diseases and Conditions Management", or no health features]. Google asks this of every app, closed tests included. [Its rules](https://support.google.com/googleplay/android-developer/answer/14738291) also cover apps that use health data for something else, and name skin care under that heading. The table above says that the skin profile is health info, so "no health features" would not fit it, although the app only looks for names in a list and gives no medical advice. |
| Financial features | "My app doesn't provide any financial features." Google asks this of every app too. |
| Ads | No |
| App access | Restricted: give the invitation key for the reviewers |
| Target audience | [13 or 16] and older, as in the privacy policy |
| Content rating | Answer Google's questionnaire; the app has no objectionable content |

## Review notes for Apple and Google

- Give the reviewers their own invitation key, and revoke it afterwards.
- "The app needs no account. Enter the key, then press Try an example or paste any ingredient list. The camera is used only to photograph labels and scan barcodes. AI explanations and reading photos with AI are optional and off at first, and the screen names the companies that receive data before the user turns either on."
- The "How Rebound works" page has a "Report a problem" link if the app is built with `SUPPORT_URL` (`OPERATIONS.md`). Google wants apps that generate content with AI to let people [report it without leaving the app](https://support.google.com/googleplay/android-developer/answer/13985936). Its examples are chatbots and image generators, so it is unclear whether this covers Rebound. If it does, a link that opens another app may not be enough.
- Encryption: `Info.plist` tells Apple that the app uses only exempt encryption (`ITSAppUsesNonExemptEncryption` is `NO`), so that it doesn't ask at every upload. The app encrypts nothing but its connections, with standard HTTPS. That HTTPS is built into Flutter and isn't Apple's own, so [Apple asks for a French encryption declaration](https://developer.apple.com/help/app-store-connect/manage-app-information/determine-and-upload-app-encryption-documentation) before the app is offered in France; leave France out until then. The US government may also expect [a yearly report](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations).
- Age rating: no objectionable content. Answer yes to AI-generated content where asked.
