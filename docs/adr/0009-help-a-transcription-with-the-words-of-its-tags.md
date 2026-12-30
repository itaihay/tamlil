# Help a Transcription with the words of its Tags

The speech model writes names and terms it seldom heard as common words that sound alike. sherpa-onnx can make words that it is given more likely, for one stream at a time. The words of a **Recording** come from its **Tags**, since **Recordings** that share names, such as those of one game or one client, already share a **Tag**. A **Tag** therefore holds words, and all of a **Recording**'s **Tags** help its **Transcription**.

**Tags** used to be nothing but names on **Entries**. They are now listed with their words in one JSON file, `Tags.json`, beside that of the **Folders**. An **Entry** and an **Unsaved Recording** still name their **Tags** themselves, as [ADR 0006](0006-record-folders-in-the-entry.md) has it for **Folders**. A **Tag** stays until the person removes it.

Only `modified_beam_search` can be helped by words. Without words, a **Transcription** goes on using `greedy_search`, which is faster and gives the **Transcript** it always did. How to search belongs to an engine and not to a stream, so there is a second engine for the streams with words, which is loaded when it is needed and let go of afterwards.

## Considered Options

- **Words that apply to every Recording.** Rejected: a word that is not said can still be heard, so the fewer there are the better.
- **`modified_beam_search` for everything.** Rejected: it took about half as long again on a computer, and would change **Transcripts** of people who have no words.
- **Keep the words on the Recordings.** Rejected: changing them would mean writing every one, and a **Tag** that nothing has would have nowhere to keep them.
- **A file for each Tag.** Rejected: there are few, and they are small.
- **Teach the person to add the forms with a prefix.** Rejected: the model divides ה, ו, ב, ל, מ, ש or וה and a word into other pieces than the word alone, so each Hebrew word is also given with every one of them, without a word about it.

## Consequences

- The words are the ones that all **Tags** of the **Recording** have when its **Transcription** begins. Later changes reach a **Transcript** only by way of **Transcribe Again**, which now works with the same model too, and replaces what that one made.
- In a **Library** from before there was a list, it is made from the names on the **Entries**. A name on a **Recording** that the list lacks is added whenever the app is opened. So a lost list costs the words and never a **Tag** that something has.
- A list that cannot be read is left as it is, not overwritten. The names on the **Recordings** work all the same, but words cannot be kept.
- Renaming or removing a **Tag** writes to several files. The list is written first when a **Tag** is renamed and last when one is removed, so that no words are lost if it is cut short.
- The engine needs the pieces that the model writes words in, with how likely each is. `scripts/fetch-model.sh` writes them to `bpe.vocab` from the `bpe.model` that ivrit.ai publishes.
- One letter that the model cannot write would make the engine leave out all words of a **Recording**. So vowel points are left out, and anything else it cannot write is taken for a space. Words in small English letters therefore help nothing by themselves, and are given in Hebrew letters too ([ADR 0010](0010-spell-english-words-with-the-summary-model.md)).
- Each piece of a word is made more likely by a score of 3, with 16 readings followed at once. In the reference **Recordings** that changed next to nothing when none of the words was said. Whether it is enough for real names has to be settled on an iPhone.
- While words help, the model is in memory twice.
- The larger model of [ADR 0008](0008-offer-a-larger-speech-model.md) is not helped by words.
