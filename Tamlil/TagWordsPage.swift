import SwiftUI
import TamlilCore
import TamlilEngine
import UniformTypeIdentifiers

private struct TypedWordsKey: EnvironmentKey {
  static var defaultValue: Binding<Bool> { .constant(false) }
}

extension EnvironmentValues {
  /// Set to whether a page has words of a Tag that are not saved, for what it is in to stay open.
  var hasTypedWords: Binding<Bool> {
    get { self[TypedWordsKey.self] }
    set { self[TypedWordsKey.self] = newValue }
  }
}

/// Let the person type the words of a Tag or take them from a text file: those of a Tag that is
/// there, or of one that is made here with a name and its words.
///
/// It is a screen of a `NavigationStack`. Nothing is kept before the person says so.
struct TagWordsPage: View {
  let library: Library<SpeechModel>

  /// The Tag whose words they are, or `nil` for one that is yet to be made.
  private let tag: Tag?

  /// Called with the Tag once it is saved.
  private let done: (Tag) -> Void

  @State private var name: String

  /// The words as they are typed, one on each line.
  @State private var typed: String

  /// What is typed in place of the spellings of some words, by the word, one on each line.
  @State private var typedSpellings: [String: String] = [:]

  @Environment(\.hasTypedWords) private var hasTypedWords
  @Environment(SummaryModels.self) private var summaryModels

  @State private var isImporting = false

  /// Whether an imported file takes the place of what is typed.
  @State private var importReplaces = false

  /// Why the last file could not be imported, or nothing could be saved.
  @State private var problem: String?

  /// Make a new Tag, which is called `name` unless the person changes that.
  init(library: Library<SpeechModel>, name: String, done: @escaping (Tag) -> Void) {
    self.library = library
    self.done = done
    tag = nil
    _name = State(initialValue: name)
    _typed = State(initialValue: "")
  }

  /// Change the words of `tag`.
  init(library: Library<SpeechModel>, tag: Tag, done: @escaping (Tag) -> Void) {
    self.library = library
    self.done = done
    self.tag = tag
    _name = State(initialValue: tag.name)
    _typed = State(initialValue: TagWords.text(of: library.words(of: tag.id)))
  }

  private var words: [String] { TagWords.list(in: typed) }

  /// How the words of the Tag are written in Hebrew letters, as far as that was worked out. It may
  /// become more while the page is open.
  private var spellings: [String: [String]] { tag.map { library.spellings(of: $0.id) } ?? [:] }

  /// What is typed of the spellings that is not what they are already, for words that stay.
  private var changedSpellings: [String: String] {
    typedSpellings.filter { word, typed in
      words.contains(word) && TagWords.list(in: typed) != spellings[word]
    }
  }

  /// Whether there is anything to lose by leaving.
  private var hasChanges: Bool {
    words != (tag.map { library.words(of: $0.id) } ?? []) || !changedSpellings.isEmpty
  }

  /// Whether the name of a new Tag is one that another has.
  private var isNameTaken: Bool {
    tag == nil && !isNameBlank && library.newTag(named: name) == nil
  }

  private var isNameBlank: Bool { name.allSatisfy(\.isWhitespace) }

  var body: some View {
    Form {
      if tag == nil {
        Section {
          TextField("Name", text: $name, prompt: Text("Name").foregroundStyle(Theme.ink2))
            .foregroundStyle(Theme.ink)
            .autocorrectionDisabled()
        } header: {
          Text("Name").foregroundStyle(Theme.ink2)
        } footer: {
          if isNameTaken {
            Text("There is already a tag with this name.")
              .foregroundStyle(Theme.warning)
          }
        }
        .sheetCells()
      }
      Section {
        TextField(
          "Words, one on each line", text: $typed,
          prompt: Text("For example:\n" + TagWords.example).foregroundStyle(Theme.ink2), axis: .vertical
        )
        .lineLimit(5...)
        .foregroundStyle(Theme.ink)
        .autocorrectionDisabled()
        // They are Hebrew, whatever the language of the phone.
        .environment(\.layoutDirection, .rightToLeft)
        .multilineTextAlignment(.leading)
      } header: {
        Text("Words").foregroundStyle(Theme.ink2)
      } footer: {
        VStack(alignment: .leading, spacing: Theme.Distance.close) {
          if let problem {
            Text(problem)
              .foregroundStyle(Theme.warning)
          }
          Text(
            "Names and terms that come up in these recordings. Write one word or phrase on each "
              + "line. They help to get them right when a recording with this tag is transcribed.")
          if words.contains(where: { HebrewSpelling.isNeeded(for: $0) && spellings[$0] == nil }) {
            Text(
              summaryModels.current == nil
                ? "Words in English letters help once they are written in Hebrew ones. Tamlil does "
                  + "that when the summary model is on the phone, which you can get in Settings."
                : "Words in English letters help once they are written in Hebrew ones. Tamlil does "
                  + "that by itself after you save, and shows them here.")
          }
          if tag != nil {
            Text(
              "Transcripts you have stay as they are. To use new words for one, open it and choose "
                + "Transcribe Again.")
          }
        }
        .foregroundStyle(Theme.ink2)
      }
      .sheetCells()
      let spelled = words.filter { spellings[$0] != nil }
      if !spelled.isEmpty {
        Section {
          ForEach(spelled, id: \.self) { spellingRow(of: $0) }
        } header: {
          Text("In Hebrew Letters").foregroundStyle(Theme.ink2)
        } footer: {
          Text(
            "How your English words sound, one spelling on each line. Change what isn't right, or "
              + "clear it for a word to go without.")
            .foregroundStyle(Theme.ink2)
        }
        .sheetCells()
      }
      Section { importButton }
        .sheetCells()
    }
    .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
    .scrollDismissesKeyboard(.interactively)
    .sheetBackground()
    .noticesAtTop(isOnRaised: true)
    .navigationTitle(tag?.name ?? "New Tag")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button(tag == nil ? "Create" : "Save", action: save)
          .disabled(isNameBlank || isNameTaken)
      }
    }
    .interactiveDismissDisabled(hasChanges)
    .onChange(of: hasChanges) { hasTypedWords.wrappedValue = hasChanges }
    .onDisappear { hasTypedWords.wrappedValue = false }
    .fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText]) { result in
      switch result {
      case .success(let file): takeWords(from: file)
      case .failure: report(WordImportFailure.unreadable.message)
      }
    }
  }

  /// Show how `word` is written in Hebrew letters, below the word, for the person to change.
  private func spellingRow(of word: String) -> some View {
    VStack(alignment: .leading, spacing: Theme.Distance.close) {
      Text(isolated(word))
        .font(Theme.Style.small)
        .foregroundStyle(Theme.ink2)
        .accessibilityHidden(true)
      TextField(
        "\(word) in Hebrew letters",
        text: Binding {
          typedSpellings[word] ?? TagWords.text(of: spellings[word] ?? [])
        } set: {
          typedSpellings[word] = $0
        }, prompt: Text("None").foregroundStyle(Theme.ink2), axis: .vertical
      )
      .foregroundStyle(Theme.ink)
      .autocorrectionDisabled()
      .multilineTextAlignment(.leading)
      .accessibilityLabel("\(word) in Hebrew letters")
    }
    .environment(\.layoutDirection, .rightToLeft)
  }

  /// Offer to import a file, asking what is to become of the words there are, if any.
  @ViewBuilder private var importButton: some View {
    let label = Label("Import from Text File", systemImage: "document.badge.plus")
    if words.isEmpty {
      Button { startImporting(replacing: true) } label: { label }
    } else {
      Menu {
        Button("Add to These Words", systemImage: "plus") { startImporting(replacing: false) }
        Button("Replace These Words", systemImage: "arrow.triangle.2.circlepath") {
          startImporting(replacing: true)
        }
      } label: {
        label
      }
    }
  }

  private func startImporting(replacing: Bool) {
    importReplaces = replacing
    problem = nil
    isImporting = true
  }

  /// Put the words of `file` with those that are typed or in their place, for the person to look at
  /// before they are saved.
  private func takeWords(from file: URL) {
    do throws(WordImportFailure) {
      let imported = try TagWords.list(inFile: file)
      let all = importReplaces ? imported : words + imported
      typed = TagWords.text(of: TagWords.list(in: TagWords.text(of: all)))
      AccessibilityNotification.Announcement("Words imported").post()
    } catch {
      report(error.message)
    }
  }

  private func save() {
    do throws(TagFailure) {
      if let tag {
        try library.setWords(typed, of: tag.id, spellings: changedSpellings)
        done(tag)
      } else {
        done(try library.makeTag(named: name, words: typed))
      }
    } catch {
      report(error.message)
    }
  }

  private func report(_ text: String) {
    problem = text
    AccessibilityNotification.Announcement(text).post()
  }
}

/// Show the words of a Tag that is there, in a sheet.
struct TagWordsSheet: View {
  let library: Library<SpeechModel>
  let tag: Tag

  /// Called when the person has saved them, or backs out.
  let close: () -> Void

  var body: some View {
    NavigationStack {
      TagWordsPage(library: library, tag: tag) { _ in close() }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
        }
    }
  }
}
