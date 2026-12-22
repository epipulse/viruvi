package org.epinava.viruvi

import android.accounts.Account
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.content.FileProvider
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationRequest.ResourceParameter
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.ClearTokenRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Google file access, secrets and PDF opening. Everything else is in Dart. */
class MainActivity : FlutterActivity() {
    private val askCode = 7301
    private var waiting: MethodChannel.Result? = null
    private val prefs get() = getSharedPreferences("google", Context.MODE_PRIVATE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "viruvi/android")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "authorize" -> authorize(call, result)
                        "clearToken" -> Identity.getAuthorizationClient(this)
                            .clearToken(ClearTokenRequest.builder().setToken(call.arguments as String).build())
                            .addOnCompleteListener { result.success(null) }
                        "forget" -> { prefs.edit().clear().apply(); result.success(null) }
                        "seal" -> result.success(seal(call.arguments as String))
                        "unseal" -> result.success(unseal(call.arguments as String))
                        "openPdf" -> openPdf(call.arguments as String, result)
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("failed", e.message ?: e.javaClass.simpleName, null)
                }
            }
    }

    private fun authorize(call: MethodCall, result: MethodChannel.Result) {
        val interactive = call.argument<Boolean>("interactive") == true
        val pick = call.argument<Boolean>("pick") == true
        val account = prefs.getString("account", null)
        if (!interactive && !prefs.getBoolean("signedIn", false)) {
            result.error("needs_ui", null, null)
            return
        }
        val b = AuthorizationRequest.builder()
            .setRequestedScopes(listOf(Scope("https://www.googleapis.com/auth/drive.file")))
        if (account != null) b.setAccount(Account(account, "com.google"))
        if (pick) {
            b.setOptOutIncludingGrantedScopes(true)
            b.setPrompt(AuthorizationRequest.Prompt.CONSENT)
            b.addResourceParameter(ResourceParameter.PICKER_OAUTH_TRIGGER, "true")
            call.argument<String>("mime")?.takeIf { it.isNotEmpty() }
                ?.let { b.addResourceParameter(ResourceParameter.PICKER_MIMETYPES, it) }
            call.argument<String>("fileId")?.takeIf { it.isNotEmpty() }
                ?.let { b.addResourceParameter(ResourceParameter.PICKER_FILE_IDS, it) }
        } else if (interactive && account == null) {
            b.setPrompt(AuthorizationRequest.Prompt.SELECT_ACCOUNT)
        }
        Identity.getAuthorizationClient(this).authorize(b.build())
            .addOnSuccessListener { r ->
                val ui = r.pendingIntent
                when {
                    !r.hasResolution() || ui == null -> finishAuth(r, result)
                    !interactive -> result.error("needs_ui", null, null)
                    waiting != null -> result.error("busy", "Sign-in is already open.", null)
                    else -> {
                        waiting = result
                        try {
                            startIntentSenderForResult(ui.intentSender, askCode, null, 0, 0, 0)
                        } catch (e: Exception) {
                            waiting = null
                            result.error("failed", e.message, null)
                        }
                    }
                }
            }
            .addOnFailureListener { result.error("failed", it.message, null) }
    }

    @Deprecated("Needed by startIntentSenderForResult")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != askCode) return
        val result = waiting ?: return
        waiting = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.error("cancelled", null, null)
            return
        }
        try {
            finishAuth(Identity.getAuthorizationClient(this).getAuthorizationResultFromIntent(data), result)
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }

    @Suppress("DEPRECATION")
    private fun finishAuth(r: AuthorizationResult, result: MethodChannel.Result) {
        val token = r.accessToken
        if (token == null) {
            result.error("failed", "Google returned no access.", null)
            return
        }
        val edit = prefs.edit().putBoolean("signedIn", true)
        r.toGoogleSignInAccount()?.email?.let { edit.putString("account", it) }
        edit.apply()
        result.success(mapOf("token" to token, "picked" to r.tokenResponseParams?.getString("picked_file_ids")))
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey("viruvi", null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(
                KeyGenParameterSpec.Builder("viruvi", KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build()
            )
            generateKey()
        }
    }

    private fun seal(s: String): String {
        val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        return Base64.encodeToString(c.iv + c.doFinal(s.toByteArray()), Base64.NO_WRAP)
    }

    private fun unseal(s: String): String {
        val b = Base64.decode(s, Base64.NO_WRAP)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
            .apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, b, 0, 12)) }
        return String(c.doFinal(b, 12, b.size - 12))
    }

    private fun openPdf(path: String, result: MethodChannel.Result) {
        val uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))
        val view = Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/pdf")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            startActivity(view)
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("failed", "Install a PDF reader to open this file.", null)
        }
    }
}
