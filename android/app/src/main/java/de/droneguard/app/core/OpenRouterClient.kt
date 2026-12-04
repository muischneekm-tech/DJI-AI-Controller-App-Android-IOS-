package de.droneguard.app.core

import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.TimeUnit

sealed class OpenRouterError(message: String) : Exception(message) {
    object NotConfigured : OpenRouterError("Kein OpenRouter-Schluessel hinterlegt.")
    class BadResponse(code: Int, body: String) : OpenRouterError("OpenRouter antwortete mit HTTP $code: ${body.take(200)}")
    object InvalidPayload : OpenRouterError("OpenRouter-Antwort war kein gueltiges JSON.")
    object EmptyResponse : OpenRouterError("OpenRouter-Antwort war leer.")
}

class OpenRouterClient(
    private val apiKey: String,
    private val baseUrl: String = "https://openrouter.ai/api/v1",
    private val model: String = "google/gemini-2.0-flash-001",
    private val siteUrl: String? = null,
    private val appName: String? = "DroneGuard",
    timeoutSeconds: Long = 20
) {
    val isConfigured: Boolean get() = apiKey.isNotEmpty()

    private val client = OkHttpClient.Builder()
        .connectTimeout(timeoutSeconds, TimeUnit.SECONDS)
        .readTimeout(timeoutSeconds, TimeUnit.SECONDS)
        .writeTimeout(timeoutSeconds, TimeUnit.SECONDS)
        .build()

    fun analyze(jpegBase64: String, prompt: String, imageMimeType: String = "image/jpeg"): VisionAnalysis {
        if (!isConfigured) throw OpenRouterError.NotConfigured

        val content = JSONArray().apply {
            put(org.json.JSONObject().apply { put("type", "text"); put("text", prompt) })
            put(org.json.JSONObject().apply {
                put("type", "image_url")
                put("image_url", org.json.JSONObject().apply {
                    put("url", "data:$imageMimeType;base64,$jpegBase64")
                })
            })
        }

        val bodyJson = JSONObject().apply {
            put("model", model)
            put("messages", JSONArray().apply {
                put(org.json.JSONObject().apply {
                    put("role", "user")
                    put("content", content)
                })
            })
            put("temperature", 0.1)
            put("max_tokens", 700)
            put("response_format", JSONObject().apply { put("type", "json_object") })
        }

        val request = Request.Builder()
            .url("$baseUrl/chat/completions")
            .post(bodyJson.toString().toRequestBody("application/json".toMediaType()))
            .header("Content-Type", "application/json")
            .header("Authorization", "Bearer $apiKey")
            .apply {
                if (siteUrl != null) header("HTTP-Referer", siteUrl)
                if (appName != null) header("X-Title", appName)
            }
            .build()

        client.newCall(request).execute().use { response ->
            val raw = response.body?.string().orEmpty()
            if (!response.isSuccessful) throw OpenRouterError.BadResponse(response.code, raw)
            val envelope = try { JSONObject(raw) } catch (_: Exception) { throw OpenRouterError.InvalidPayload }
            val choices = envelope.optJSONArray("choices") ?: throw OpenRouterError.EmptyResponse
            val first = choices.optJSONObject(0) ?: throw OpenRouterError.EmptyResponse
            val message = first.optJSONObject("message") ?: throw OpenRouterError.EmptyResponse
            val contentText = message.optString("content")
            if (contentText.isBlank()) throw OpenRouterError.EmptyResponse
            val analysis = VisionAnalysisParser.parse(contentText)
                ?: throw OpenRouterError.InvalidPayload
            return analysis
        }
    }
}
