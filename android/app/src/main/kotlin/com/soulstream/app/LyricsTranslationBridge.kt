package com.soulstream.app

import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import com.google.mlkit.common.model.DownloadConditions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * On-device English translation. No HTTP requests carrying lyric text, no
 * keys and no storage/logging of listener text. Language models are only
 * downloaded when the listener enabled translation and Wi-Fi is available.
 */
class LyricsTranslationBridge(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.soulstream.app/lyrics_translation")
    private class Request(val result: MethodChannel.Result, val lines: List<String>) {
        val identifier = LanguageIdentification.getClient()
        var translator: Translator? = null
        var finished = false
    }
    private var current: Request? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> {
                    cancel()
                    result.success(null)
                }
                "translateLines" -> {
                    val raw = call.argument<List<*>>("lines")
                    if (raw == null || raw.isEmpty() || raw.size > 400 ||
                        raw.any { it !is String || it.isBlank() || it.length > 512 }) {
                        result.error("INVALID", "Unsupported lyric length", null)
                    } else {
                        val lines = raw.filterIsInstance<String>()
                        if (lines.sumOf { it.length } > 32000) {
                            result.error("INVALID", "Unsupported lyric length", null)
                        } else {
                            translate(lines, result)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun finish(request: Request, value: Map<String, Any>? = null,
                       error: String? = null) {
        if (request.finished) return
        request.finished = true
        if (current === request) current = null
        request.identifier.close()
        request.translator?.close()
        if (error != null) request.result.error(error, "Local lyrics translation unavailable", null)
        else request.result.success(value)
    }

    private fun isCurrent(request: Request) = current === request && !request.finished

    private fun cancel() {
        current?.let { finish(it, error = "CANCELLED") }
    }

    private fun translate(lines: List<String>, result: MethodChannel.Result) {
        cancel()
        val request = Request(result, lines)
        current = request
        // Language identification uses a representative sample from the
        // original text, not the optional romanized display.
        val sample = lines.joinToString(" ").take(3000)
        request.identifier.identifyLanguage(sample).addOnSuccessListener { code ->
            if (!isCurrent(request)) return@addOnSuccessListener
            val source = TranslateLanguage.fromLanguageTag(code.substringBefore('-'))
            if (source == null) {
                finish(request, error = "UNKNOWN_LANGUAGE")
                return@addOnSuccessListener
            }
            if (source == TranslateLanguage.ENGLISH) {
                finish(request, mapOf("status" to "alreadyEnglish"))
                return@addOnSuccessListener
            }
            val options = TranslatorOptions.Builder()
                .setSourceLanguage(source)
                .setTargetLanguage(TranslateLanguage.ENGLISH)
                .build()
            val translator = Translation.getClient(options)
            request.translator = translator
            val conditions = DownloadConditions.Builder().requireWifi().build()
            translator.downloadModelIfNeeded(conditions)
                .addOnSuccessListener {
                    if (isCurrent(request)) translateNext(request, 0, mutableListOf())
                }
                .addOnFailureListener { finish(request, error = "MODEL_UNAVAILABLE") }
        }.addOnFailureListener { finish(request, error = "UNKNOWN_LANGUAGE") }
    }

    private fun translateNext(request: Request, index: Int, output: MutableList<String>) {
        if (!isCurrent(request)) return
        if (index == request.lines.size) {
            finish(request, mapOf("status" to "ok", "lines" to output.toList()))
            return
        }
        val translator = request.translator ?: return finish(request, error = "UNAVAILABLE")
        translator.translate(request.lines[index])
            .addOnSuccessListener { text ->
                if (!isCurrent(request)) return@addOnSuccessListener
                if (text.isBlank()) {
                    finish(request, error = "EMPTY")
                } else {
                    output.add(text)
                    translateNext(request, index + 1, output)
                }
            }
            .addOnFailureListener { finish(request, error = "UNAVAILABLE") }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        cancel()
    }
}
