# Rebound privacy policy

> **Draft for the owner.** It describes what the code does as of December 2026. Before publishing, fill in the parts in [brackets], have it checked against the law where the app is offered, and delete this note. Publish it at a public address and build the app with `--dart-define=PRIVACY_URL=<address>`, which adds a link to it on the app's "How Rebound works" page.

Effective [date]. Rebound is provided by [legal name and address] ("we"). Questions and requests: [email address].

Rebound checks the ingredient list of a skincare product for ingredients you avoid. It has no accounts, advertising or tracking, and we do not sell data.

## What is stored on your phone

- **Your skin profile:** skin type, whether your skin often reacts, what you care about, and the ingredients you avoid. It is sent when you check a label or ask for an explanation, as described below.
- **Saved products** and their results.

**Photos never leave your phone.** The text is read there, and the app then deletes its copy of the photo. Pictures in your photo library are not changed.

On an iPhone, your own backup can include the profile and saved products. On Android, they are not part of the system backup. You can delete both in the app under "Your skin", and removing the app deletes them too.

## What we receive

- **When you add or edit a label:** its text, to check the names. **When you ask for the result:** also the kind of product and your skin profile. We use them to answer and do not store them.
- **When you add an ingredient you avoid:** the letters you type, to suggest names. **When you look up a barcode:** its number.
- **Your invitation key,** while Rebound is open to invited testers only. We store a one-way code made from it, and how many AI requests it made and when, to keep within daily limits.
- **Technical data.** Our hosting provider, [Render], can log your IP address, the time and the address requested. That address includes barcodes and the letters typed for a suggestion, but not label texts or profiles. It keeps these logs for [period].

## If you ask for an AI explanation

This happens only when you turn on or press "Explain the ingredients".

- **Tavily,** a search service, receives the ingredient names and nothing about you. It may keep search queries and use them to improve its service.
- **DeepSeek,** an AI service based in China, receives the ingredients, the kind of product and your skin profile, without your name, the product's name or your invitation key. It handles them under its own terms, may store them in China, and [may use them to improve its models – confirm for our account].

We keep the general research about ingredients, such as which studies mention them, to answer the next request sooner. It contains no profile and no product name. We do not keep your explanation, which is saved on your phone if you save the result.

Skin type and reactions can count as health data. We rely on your consent for sending them to DeepSeek. You can use Rebound without explanations, and stop asking for them at any time. We cannot take back what was already sent.

## Google's text and barcode reader

The app reads labels, and on Android also barcodes, with Google's ML Kit. The reading happens on the phone, and Google does not receive the images or the text. ML Kit does send Google technical data: the phone's model and system version, the app's version, an identifier for the installation that is not meant to identify you or your phone, speed and error information. Google uses it for diagnostics and to improve ML Kit. See [Google's description](https://developers.google.com/ml-kit/terms).

## Links

Sources open in your browser, and those websites have their own policies.

## Your rights

Depending on where you live, you can ask what we hold about you, have it corrected or deleted, or complain to a data protection authority. We hold little that we can connect to a person: for a tester, the usage record of an invitation key. Write to the address above.

## Children

Rebound is not meant for children under [13/16].

## Changes

We will publish changes here and change the date above. If a change affects what is sent to others, the app will tell you before it applies to you.
