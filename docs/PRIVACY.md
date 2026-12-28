# Rebound privacy policy

> **Draft for the owner.** It describes what the code does as of December 2026. Before publishing, fill in the parts in [brackets], have it checked against the law where the app is offered, and delete this note. Publish it at a public address and build the app with `--dart-define=PRIVACY_URL=<address>`, which adds a link to it on the app's "How Rebound works" page.

Effective [date]. Rebound is provided by [legal name and address] ("we"). Questions and requests: [email address].

Rebound checks the ingredient list of a skincare product for ingredients you avoid. It has no accounts, advertising or tracking, and we do not sell data.

## What is stored on your phone

- **Your skin profile:** skin type, whether your skin often reacts, what you care about, and the ingredients you avoid. It is sent when you check a label or ask for an explanation, as described below.
- **Saved products** and their results.
- **Ingredient lists you haven't finished checking,** with the text read from their photos.
- **Your invitation key,** in the phone's protected storage.
- **Whether you turned on "Read photos with AI".**

**Photos stay on your phone unless you turn on "Read photos with AI",** which is described below. The text is read on the phone. In both cases the app deletes its copy of the photo when it has been read. Pictures in your photo library are not changed.

On an iPhone, your own backup can include all of this. On Android, it is left out of the system backup and of a transfer to a new phone. You can delete everything but the key in the app under "Your skin". Removing the app deletes everything, except that an iPhone can keep the key.

## What we receive

- **When you add or edit a label:** its text, the kind of product and how it is used, to check the names. After a photo, this can be all the text that was read in it, not only the ingredient list. **When you ask for the result:** also your skin profile. **When you check a product again, or ask about a saved one:** also the name you gave it. We use all this to answer and do not store it.
- **When you add an ingredient you avoid:** the letters you type, to suggest names. **When you look up a barcode:** its number.
- **Your invitation key,** while Rebound is open to invited testers only. We store a one-way code made from it, when it was issued or blocked, and how many AI requests it made, to keep within the limits. The minute of each request is deleted after about a day. The number per day is kept until we delete the key: when you ask us to, or at the latest [period] after the test ends. Backups can contain it for another [period].
- **If you write to us:** your message and your address, to answer you. We delete them [period] after the matter is closed.
- **Technical data.** Our hosting provider, [Render], can log your IP address, the time and the address requested. That address includes barcodes and the letters typed for a suggestion, but not label texts or profiles. It keeps these logs for [period].

## If you have AI read your photos

The app offers this where you photograph a label. It is off until you turn on "Read photos with AI", and stays on until you turn it off there or delete everything under "Your skin".

- **What is sent:** while it is on, each photo of a label that you take or choose. The app first draws it again, which leaves out where and when it was taken and with which phone. The picture itself is not changed, so photograph only the label: people or papers beside it would be sent too.
- **Who receives it:** the photo goes through our server to **Anthropic,** an AI company in the US, which copies the ingredient list from it. Anthropic does not receive your name, your skin profile or your invitation key. We store neither the photo nor the list.
- **How long Anthropic keeps it:** it normally deletes the photo and the answer within 30 days. If its checks find a breach of its usage rules, it can keep them for up to two years. It may not train its models with them. [Confirm all three for our account.]

If the AI can't read a photo, your phone does. You can use Rebound without this. We cannot take back what was already sent.

## If you ask for an AI explanation

This happens only when you turn on "Explain the ingredients with AI" for a label, press "Explain the ingredients" on a result, or press "Try again" after it failed. Checking a product again does not ask for a new explanation by itself.

- **Tavily,** a search service, receives the names of the ingredients and nothing about you. It may keep search queries and use them to improve its service.
- **DeepSeek,** an AI service based in China, receives the ingredients, the kind of product, how it is used, and your skin profile, including the ingredients you avoid. It does not receive your name, the product's name or your invitation key. It handles them under its own terms, may store them in China, and [may use them to improve its models – confirm for our account].

While "Explain the ingredients with AI" is on, the app also offers to look up a name on your label that it doesn't know. If you press that, the same goes to both, except your skin profile.

Only names that we recognize as ingredients, or that look like a misspelling of one, are sent on. Any other text on the label, such as a brand or an address, stays with Rebound and is not stored.

We keep the general research about ingredients, such as which studies mention them, to answer the next request sooner. It contains no profile and no product name. We do not keep your explanation, which is saved on your phone if you save the result.

Skin type and reactions can count as health data. We rely on your consent for sending them to DeepSeek. You can use Rebound without explanations, and stop asking for them at any time. We cannot take back what was already sent.

## Google's text and barcode reader

The app reads barcodes on Android, and labels unless AI does, with Google's ML Kit. The reading happens on the phone, and Google does not receive the images or the text. ML Kit does send Google technical data: the phone's model and system version, the app's version, an identifier for the installation that is not meant to identify you or your phone, speed and error information. Google uses it for diagnostics and to improve ML Kit. See [Google's description](https://developers.google.com/ml-kit/terms).

## Links

Sources open in your browser, and those websites have their own policies.

## Your rights

Depending on where you live, you can ask what we hold about you, have it corrected or deleted, or complain to a data protection authority. We hold little that we can connect to a person: for a tester, the usage record of an invitation key. To have it deleted, write to the address above and include the key, because we can't tell from your name which one is yours. The key stops working then.

## Children

Rebound is not meant for children under [13/16].

## Changes

We will publish changes here and change the date above. If a change affects what is sent to others, the app will tell you before it applies to you.
