/// Leave out the marks that keep a name apart from the text around it.
func plain(_ text: String) -> String {
  text.filter { $0 != "\u{2068}" && $0 != "\u{2069}" }
}
