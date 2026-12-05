package com.kokoiro.xyz.pica_comic

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

/** Copies a user-selected SAF tree; no all-files permission is required. */
class ComicDirectoryPicker(private val activity: Activity) {
    companion object { const val REQUEST = 9276 }
    private var pending: MethodChannel.Result? = null
    private var bytesCopied = 0L
    private var filesCopied = 0
    private val imageExtensions = setOf("jpg", "jpeg", "png", "webp", "gif", "bmp", "avif")

    fun pick(result: MethodChannel.Result) {
        if (pending != null) { result.error("busy", "正在读取漫画文件夹", null); return }
        pending = result
        try {
            activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }, REQUEST)
        } catch (error: Exception) {
            pending = null
            result.error("picker", error.message, null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST) return
        val result = pending ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            result.success(null)
            return
        }
        Thread {
            val staging = File(activity.cacheDir, "comic-import-" + UUID.randomUUID())
            try {
                if (!staging.mkdir()) throw IllegalStateException("无法创建导入缓存")
                bytesCopied = 0
                filesCopied = 0
                val documentId = DocumentsContract.getTreeDocumentId(uri)
                val documentUri = DocumentsContract.buildDocumentUriUsingTree(uri, documentId)
                var title = "本地漫画"
                activity.contentResolver.query(documentUri,
                    arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) title = it.getString(0) ?: title
                }
                copyTree(uri, documentId, staging, 0)
                activity.runOnUiThread {
                    pending = null
                    result.success(mapOf("path" to staging.absolutePath, "name" to title))
                }
            } catch (error: Exception) {
                staging.deleteRecursively()
                activity.runOnUiThread {
                    pending = null
                    result.error("import", error.message, null)
                }
            }
        }.start()
    }

    private fun copyTree(tree: Uri, documentId: String, destination: File, depth: Int) {
        if (depth > 32) throw IllegalArgumentException("漫画目录层级过深")
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, documentId)
        val columns = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
        val cursor = activity.contentResolver.query(children, columns, null, null, null)
            ?: throw IllegalStateException("无法读取漫画文件夹")
        cursor.use {
            while (it.moveToNext()) {
                val id = it.getString(0)
                val name = it.getString(1) ?: throw IllegalArgumentException("文件名为空")
                val mime = it.getString(2)
                if (name.contains('/') || name.contains('\\') || name == "." || name == ".." ||
                    name.contains('\u0000')) throw IllegalArgumentException("文件名无效")
                if (name.startsWith(".") || name == "__MACOSX") continue
                val target = File(destination, name)
                if (target.exists()) throw IllegalArgumentException("漫画目录包含重名文件")
                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    if (!target.mkdir()) throw IllegalStateException("无法创建章节目录")
                    copyTree(tree, id, target, depth + 1)
                } else if (name.substringAfterLast('.', "").lowercase() in imageExtensions) {
                    if (++filesCopied > 50000) throw IllegalArgumentException("漫画文件数量过多")
                    val source = DocumentsContract.buildDocumentUriUsingTree(tree, id)
                    val input = activity.contentResolver.openInputStream(source)
                        ?: throw IllegalStateException("无法读取漫画图片")
                    input.use { stream ->
                        target.outputStream().use { output ->
                            val buffer = ByteArray(64 * 1024)
                            var imageBytes = 0L
                            while (true) {
                                val count = stream.read(buffer)
                                if (count < 0) break
                                imageBytes += count
                                bytesCopied += count
                                if (imageBytes > 128L * 1024 * 1024 || bytesCopied > 4L * 1024 * 1024 * 1024)
                                    throw IllegalArgumentException("漫画图片或目录过大")
                                output.write(buffer, 0, count)
                            }
                        }
                    }
                }
            }
        }
    }
}
