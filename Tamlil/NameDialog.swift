import SwiftUI

/// Ask for a name, saying why the last one was refused if it was.
///
/// A dialog closes on every answer, and SwiftUI does not open one again while it is
/// closing. So whoever asks has two alike, which take turns while names are refused.
struct NameDialog: ViewModifier {
  let title: String
  @Binding var isPresented: Bool
  @Binding var name: String
  let refusal: String?
  let save: () -> Void

  func body(content: Content) -> some View {
    content.alert(title, isPresented: $isPresented) {
      TextField("Name", text: $name)
      Button("Cancel", role: .cancel) {}
      Button("Save", action: save)
        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    } message: {
      if let refusal { Text(refusal) }
    }
  }
}
