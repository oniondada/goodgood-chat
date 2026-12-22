package dev.goodgood.goodgood_chat

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "goodgood/recovery").setMethodCallHandler { call, result ->
            try {
                val slot = requireNotNull(call.argument<String>("slot"))
                require(slot.matches(Regex("[a-f0-9]{32}")))
                val alias = "recovery1-$slot"
                val file = AtomicFile(File(noBackupFilesDir, alias))
                val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                val key = store.getKey(alias, null) as? SecretKey
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                when (call.method) {
                    "clear" -> {
                        store.deleteEntry(alias)
                        file.delete()
                        result.success(null)
                    }
                    "read" -> {
                        val data = try { file.readFully() } catch (e: java.io.FileNotFoundException) { null }
                        if (data == null) result.success(null) else {
                            cipher.init(Cipher.DECRYPT_MODE, requireNotNull(key),
                                GCMParameterSpec(128, data, 0, 12))
                            result.success(cipher.doFinal(data, 12, data.size - 12))
                        }
                    }
                    "write" -> {
                        val bytes = requireNotNull(call.argument<ByteArray>("data"))
                        val secret = key ?: KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
                            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                                .setKeySize(256).build())
                            generateKey()
                        }
                        cipher.init(Cipher.ENCRYPT_MODE, secret)
                        require(cipher.iv.size == 12)
                        val encrypted = cipher.iv + cipher.doFinal(bytes)
                        val out = file.startWrite()
                        try {
                            out.write(encrypted)
                            file.finishWrite(out)
                        } catch (e: Exception) {
                            file.failWrite(out)
                            throw e
                        }
                        check(file.readFully().contentEquals(encrypted))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("storage", "Unavailable", null)
            }
        }
    }
}
