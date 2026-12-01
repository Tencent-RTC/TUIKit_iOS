import AtomicXCore

func translatedText(_ message: TranscriberMessage, roomID: String) -> String {
    let selfLanguage = AITranscriberStore.create(roomID: roomID).state.value.selfLanguage
    guard let language = TranslationLanguage(rawValue: selfLanguage.rawValue) else { return "" }
    return message.translationTexts[language] ?? ""
}
