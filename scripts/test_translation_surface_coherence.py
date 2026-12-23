"""Translation entry points may not bypass the offline quality or ownership gates."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
COORD = (ROOT / "Sayboard/Services/LLMProcessingCoordinator.swift").read_text()
MEETING = (ROOT / "Sayboard/Services/MeetingRecordingCoordinator.swift").read_text()
SOURCE = (ROOT / "Sayboard/Services/CantoneseOutput.swift").read_text()


def section(source, start, end):
    return source.split(start, 1)[1].split(end, 1)[0]


class TranslationSurfaceCoherence(unittest.TestCase):
    def test_meeting_infers_per_chunk_without_mutating_the_record(self):
        meeting = section(COORD, "func translateMeetingChunks(", "private func beginVoiceProcessing(")
        chunk = section(COORD, "private func processVoiceChunk(", "private func previewHandler(")
        self.assertIn("self.processVoiceChunk(chunks[current], options: options)", meeting)
        self.assertIn("sourceIsCantonese explicitSource: Bool? = nil", chunk)
        self.assertIn("CantoneseOutput.translationSource(", chunk)
        self.assertIn("onTranslated(current + 1, displayed)", meeting)
        translation = section(MEETING, "func translateRecord(", "func cancelTranslation(")
        self.assertNotRegex(translation, r"\.transcript\s*=")
        self.assertIn("includeTranscript: false", translation)

    def test_keyboard_translate_reuses_guarded_worker_not_legacy_prompt(self):
        keyboard = section(COORD, "private func handleProcessingRequest(", "private func validateRequest(")
        self.assertIn("result = await self.processVoiceChunks(", keyboard)
        self.assertIn("sourceIsCantonese: knownCantonese", keyboard)
        self.assertIn("sourceLanguage: validated.request.language", keyboard)
        self.assertIn("keyboardRequestID: validated.request.requestID", keyboard)
        self.assertIn("ContinuousClock.now.advanced(by: .seconds(145))", keyboard)
        self.assertIn("deadline: translationDeadline", keyboard)
        self.assertIn("operationDeadline: deadline", COORD)
        self.assertIn("min(perAttemptDeadline, remainingOperationSeconds", COORD)
        chunk = section(COORD, "private func processVoiceChunk(", "private func canContinueTranslation(")
        self.assertLess(chunk.index("canContinueTranslation(keyboardRequestID:"),
                        chunk.index("runInferenceWithTimeout("))
        self.assertIn("} else {\n      let systemPrompt = self.buildSystemPrompt", keyboard)
        self.assertNotIn("VoiceOutputPrompt.systemPrompt(for:", COORD)
        self.assertLess(keyboard.index("LLMOperationPolicy.canPublish("),
                        keyboard.index("LLMBridge.writeResult(finalResult"))
        self.assertIn("cancelled: Task.isCancelled", keyboard)

    def test_relative_day_protection_applies_to_every_translation_surface(self):
        chunk = section(COORD, "private func processVoiceChunk(", "private func canContinueTranslation(")
        self.assertIn("let dayContext = ConversationTranslationContext(", chunk)
        self.assertIn('sourceLanguage: sourceIsCantonese ? "yue" : (conversation?.sourceLanguage ?? sourceLanguage)', chunk)
        self.assertIn("dayContext.preservesRelativeDay(source: input, output: candidate, options: options)", chunk)
        self.assertIn("!dayContext.preservesRelativeDay(source: input, output: output, options: options)", chunk)
        self.assertNotIn("conversation?.preservesRelativeDay", chunk)
        dictation = (ROOT / "Sayboard/Services/SpeechRecognitionService+Transcription.swift").read_text()
        self.assertIn("preferredLanguages.count == 1 ? preferredLanguages.first : nil", SOURCE)
        self.assertIn("sourceLanguage: source.languageHint", dictation)

    def test_one_known_source_day_does_not_allow_added_conflicting_days(self):
        day_policy = (ROOT / "Shared/ConversationTurn.swift").read_text()
        self.assertIn("return translated.isEmpty || translated == days", day_policy)
        self.assertNotIn("!translated.isDisjoint(with: days)", day_policy)
        self.assertIn("frühen|späten|nächsten|folgenden", day_policy)
        fixture = (ROOT / "scripts/verify-conversation-turns.swift").read_text()
        self.assertIn("morgen oder gestern", fixture)
        self.assertIn("Heute am frühen Morgen", fixture)

    def test_dictation_translation_does_not_convert_or_dismiss_the_spoken_source(self):
        dictation = (ROOT / "Sayboard/Services/SpeechRecognitionService+Transcription.swift").read_text()
        live = (ROOT / "Sayboard/Services/SpeechRecognitionService+ExperimentalLive.swift").read_text()
        self.assertIn("CantoneseOutput.sourceForDictation(", dictation)
        self.assertIn("CantoneseOutput.sourceForDictation(", live)
        self.assertIn("target: self.settings.voiceOutputConfiguration.target", live)
        self.assertIn("sourceIsCantonese: source.knownCantonese", dictation)
        self.assertIn("sourceIsCantonese: Bool? = nil", COORD)
        route = section(SOURCE, "static func sourceForDictation(", "static func translationSource(")
        self.assertIn("if target == .original", route)
        self.assertIn("let source = sourceText(text, preferredLanguages: preferredLanguages)", route)
        self.assertIn('hanLanguages.count == 1 && hanLanguages.contains("yue")', route)
        self.assertIn("onlyCantoneseHanPreference && hasChineseText(text) ? true : nil", route)
        self.assertIn("return .init(text: text, knownCantonese: knownCantonese", route)
        self.assertNotIn("VoiceOutputScriptPolicy.simplify(", route)
        self.assertIn("self.currentRawTranscription = rawText", dictation)

    def test_inference_copy_uses_explicit_language_or_lexical_evidence(self):
        self.assertIn("static func translationSource(", SOURCE)
        self.assertIn("ConversationTurnPolicy.sourceLanguage(", SOURCE)
        self.assertIn("knownCantonese ??", SOURCE)
        self.assertIn('preferredLanguages: isCantonese ? ["yue"] : []', SOURCE)
        self.assertIn("options.target != .original", COORD)


class VoiceControlCoherence(unittest.TestCase):
    def test_primary_mic_has_one_shared_hierarchy_and_real_state(self):
        for file in ("HistoryListView", "ConversationView", "MeetingRecordsView"):
            source = (ROOT / f"Sayboard/Views/{file}.swift").read_text()
            self.assertIn("HostRecordingControlLabel(", source, file)
        chrome = (ROOT / "Sayboard/Views/HostChrome.swift").read_text()
        self.assertIn('Image(systemName: "waveform")', chrome)
        self.assertIn("if self.recording && !self.working", chrome)
        self.assertIn('Image(systemName: "hourglass")', chrome)
        self.assertIn("self.reduceMotion", chrome)
        self.assertIn(".hostCircularControl(size: self.size)", chrome)
        self.assertIn(".accessibilityHidden(true)", chrome)

    def test_busy_visuals_do_not_enable_recording_or_change_geometry(self):
        history = (ROOT / "Sayboard/Views/HistoryListView.swift").read_text()
        meeting = (ROOT / "Sayboard/Views/MeetingRecordsView.swift").read_text()
        conversation = (ROOT / "Sayboard/Views/ConversationView.swift").read_text()
        self.assertIn("inline: true, size: HostChrome.touchTarget", history)
        self.assertIn("self.practiceToken != nil && self.speechService.isRecording", history)
        self.assertIn("self.practiceToken != nil && self.speechService.isStopping", history)
        self.assertIn("self.recorder.isFinalizing || self.recorder.translatingRecordID != nil", meeting)
        self.assertIn("self.conversation.processing && speakerOwnsLastTurn", conversation)


if __name__ == "__main__":
    unittest.main()
