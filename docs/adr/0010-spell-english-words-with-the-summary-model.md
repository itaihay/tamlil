# Spell the English words of a Tag with the summary model

The speech model writes English words by their sound in Hebrew letters, so a word of a **Tag** in English letters does not help a **Transcription** ([ADR 0009](0009-help-a-transcription-with-the-words-of-its-tags.md)). Tamlil therefore works out **Spellings** of such a word, as "פיירבול" for "fireball", and gives them to the speech model beside the person's own words. The summary model writes them, since it is the one thing on the phone that can. It is never downloaded for this ([ADR 0007](0007-download-the-summary-model.md)).

How well it does was tried first, on a computer with the files and the settings of the app, with 40 terms: 32 of Dungeons & Dragons and 8 others. Judged by reading, Gemma 4 E4B, the default, gave at least one usable **Spelling** for all but about three, among them פיירבול, ביהולדר, אלדריץ' בלאסט and דאטה סט. It was wrong for "advantage", "Kubernetes" and "machine learning". Gemma 4 E2B was much weaker, with about 25 usable: it got the common ones right, and others wrong or in other alphabets. Whether the **Spellings** are what the speech model writes has to be settled on an iPhone.

**Spellings** are written last of all in the **Line**. Whatever is put in the **Line** stops the one being written, which begins again afterwards, so that nothing waits for it.

## Considered Options

- **Rules or a list of words.** Rejected: English is not written as it sounds, and names of games are in no list.
- **Ask the person to write the Spellings.** Rejected: that is the work this saves. They can still change them.
- **All words of a Tag in one request.** Rejected: a wrong line would shift the others, and one word takes little time once the model is in memory.
- **Let a Spelling that has begun finish.** Rejected: a **Transcription** would wait for it.
- **Drop the person's English line once it is spelled.** Rejected: it is what they typed, and what the **Spellings** are made of again when they change it.

## Consequences

- **Spellings** are kept in `Tags.json` beside the words, by the word they belong to, which raised its format to 2. A word without any there has yet to be spelled. An empty list means that none was usable or that the person cleared them, and is not filled again.
- An answer is dropped if it has other letters than Hebrew ones or is far longer than the word. A **Spelling** that is only wrong cannot be told, so the person sees them all.
- If the model fails on one word, the others are not tried until the app next comes to the foreground, since what is wrong is then the model or the memory.
- It has no background task. When the person leaves the app, it goes on when they are back.
- Words that Gemma 4 E2B could not spell are not tried again when the person changes to E4B.
