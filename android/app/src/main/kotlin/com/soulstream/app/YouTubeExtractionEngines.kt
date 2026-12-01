package com.soulstream.app

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.stream.StreamInfo
import java.net.HttpURLConnection
import java.net.URL

/** Native extraction adapters; media URLs are ephemeral and must not be persisted. */
object YouTubeExtractionEngines {
    @Volatile private var newPipeReady = false

    private fun initializeNewPipe() {
        if (newPipeReady) return
        synchronized(this) {
            if (newPipeReady) return
            NewPipe.init(object : Downloader() {
                override fun execute(request: Request): Response {
                    val connection = URL(request.url()).openConnection() as HttpURLConnection
                    connection.requestMethod = request.httpMethod()
                    connection.connectTimeout = 15000
                    connection.readTimeout = 20000
                    connection.instanceFollowRedirects = true
                    request.headers().forEach { (name, values) ->
                        values.forEach { value -> connection.addRequestProperty(name, value) }
                    }
                    request.dataToSend()?.let { body ->
                        connection.doOutput = true
                        connection.outputStream.use { it.write(body) }
                    }
                    val status = connection.responseCode
                    val stream = if (status >= 400) connection.errorStream else connection.inputStream
                    val body = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
                    val headers = connection.headerFields.filterKeys { it != null }
                        .mapValues { (_, values) -> values ?: emptyList() }
                    return Response(status, connection.responseMessage ?: "", headers, body, connection.url.toString())
                }
            }, Localization.DEFAULT)
            newPipeReady = true
        }
    }

    suspend fun extractWithNewPipe(videoId: String): Map<String, Any?> = withContext(Dispatchers.IO) {
        require(videoId.matches(Regex("[A-Za-z0-9_-]{11}"))) { "Invalid YouTube video ID" }
        initializeNewPipe()
        val info = StreamInfo.getInfo(NewPipe.getService("YouTube"), "https://www.youtube.com/watch?v=$videoId")
        val audio = info.audioStreams.filter { it.isUrl && it.content.startsWith("https://") }
            .maxByOrNull { it.averageBitrate }
            ?: throw IllegalStateException("NewPipeExtractor returned no direct audio stream")
        mapOf(
            "engine" to "NewPipeExtractor",
            "videoId" to videoId,
            "title" to info.name,
            "artist" to info.uploaderName,
            "durationMs" to info.duration * 1000L,
            "audioUrl" to audio.content,
            "mimeType" to audio.format?.mimeType,
            "bitrate" to audio.averageBitrate
        )
    }

    suspend fun extractWithInnerTube(videoId: String): Map<String, Any?> = withContext(Dispatchers.IO) {
        require(videoId.matches(Regex("[A-Za-z0-9_-]{11}"))) { "Invalid YouTube video ID" }
        val httpClient = io.ktor.client.HttpClient(io.ktor.client.engine.okhttp.OkHttp)
        try {
            val innerTube = com.metrolist.innertubex.InnerTube(httpClient = httpClient)
            val configStore = com.metrolist.innertubex.cipher.RemotePlayerConfigStore(
                httpClient = innerTube.httpClient,
                repository = com.metrolist.innertubex.cipher.PlayerConfigRepository.disabled()
            )
            val cipher = com.metrolist.innertubex.cipher.YouTubeCipherService(innerTube.httpClient, configStore)
            val extractor = com.metrolist.innertubex.extraction.InnerTubeExtractor(
                configParser = com.metrolist.innertubex.extraction.YtConfigParserImpl(
                    innerTube.httpClient, innerTube, configStore, cipherService = cipher
                ),
                cipherService = cipher,
                innerTube = innerTube
            )
            val stream = extractor.extract(
                videoId = videoId,
                hints = com.metrolist.innertubex.extraction.ContentHints(wantVideo = false).withStreamCapabilities(
                    allowHls = false, allowSabr = false, allowBoundedRange = true, allowProgressive = false
                ),
                audioQuality = com.metrolist.innertubex.extraction.AudioQuality.HIGH
            ) ?: throw IllegalStateException("InnerTubeX returned no audio stream")
            val metadata = stream.mediaMetadata
            mapOf(
                "engine" to "InnerTubeX",
                "videoId" to videoId,
                "title" to (metadata?.title ?: "YouTube video"),
                "artist" to (metadata?.author ?: "YouTube"),
                "durationMs" to ((metadata?.durationSeconds ?: 0L) * 1000L),
                "audioUrl" to stream.audioUrl,
                "mimeType" to stream.mimeType,
                "bitrate" to stream.bitrate,
                "headers" to stream.headers
            )
        } finally {
            httpClient.close()
        }
    }
}