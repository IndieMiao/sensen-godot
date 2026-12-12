package com.sensen.map

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.security.MessageDigest
import java.util.concurrent.ExecutorService
import java.util.zip.GZIPInputStream

/** C-716: a chunk on the device: its header and its GLB files (null when the chunk has none). */
internal data class CityLoaded(val hash: String, val chunk: CityChunk, val tile: File?, val gear: File?)

/**
 * C-716: the city chunks kept on the device (C-712 §3.4: the game keeps its own cache by chunk and version, least
 * recently used out first, rather than relying on Mapbox's network cache) and the downloads that fill it. One file
 * set per chunk version: `<key>.<hash>.json` (the header, written last, so its presence means the set is complete),
 * `.tile.glb`, `.gear.glb`. Chunks in use ([pin]) are never evicted. Network and disk work runs on [io]; results come
 * back through [post] (the main thread on the phone). [base] URLs end in "/": https, or file:// for local test data.
 */
internal class CityChunkCache(
    private val dir: File,
    private val budgetBytes: Long,
    private val io: ExecutorService,
    private val post: (Runnable) -> Unit,
    private val log: (String) -> Unit = {},
) {
    private class Entry(val name: String, var bytes: Long, var used: Long)
    private val entries = linkedMapOf<String, Entry>() // guarded by this
    private val pinned = mutableSetOf<String>() // guarded by this
    private val inFlight = mutableSetOf<String>() // main thread only
    @Volatile private var closed = false
    private var clock = 0L // guarded by this; a counter, so the order holds even within one millisecond

    init {
        io.execute {
            dir.mkdirs()
            val files = dir.listFiles().orEmpty()
            for (f in files) if (f.name.endsWith(".tmp")) f.delete()
            val complete = files.filter { it.name.endsWith(".json") && it.name != MANIFEST }.map { it.name.removeSuffix(".json") }.toSet()
            for (f in files) {
                val name = f.name.substringBefore(".tile.glb").substringBefore(".gear.glb").removeSuffix(".json")
                if (name !in complete && f.name != MANIFEST && f.name != MANIFEST_BASE) f.delete() // An interrupted write.
            }
            synchronized(this) {
                for (name in complete.sortedBy { File(dir, "$it.json").lastModified() }) entries[name] = Entry(name, sizeOf(name), ++clock)
            }
            trim()
        }
    }

    private fun sizeOf(name: String) = listOf("$name.json", "$name.tile.glb", "$name.gear.glb").sumOf { File(dir, it).length() }
    val bytes: Long get() = synchronized(this) { entries.values.sumOf { it.bytes } }

    /** Chunks drawn now: kept whatever the budget (the drawn set is bounded by CityPayload.MAX_REGISTERED). */
    fun pin(names: Collection<String>) = synchronized(this) { pinned.clear(); pinned.addAll(names); Unit }

    /** The manifest from [base]; the last one fetched from the same base if the network fails (offline, a 404). */
    fun manifest(base: String, done: (String?) -> Unit) {
        io.execute {
            val fresh = runCatching { String(gunzip(read("${base}manifest.json", CityPayload.MAX_MANIFEST_BYTES)), Charsets.UTF_8) }
                .onFailure { log("manifest ${base}: ${it.message}") }.getOrNull()
            val raw = if (fresh != null && runCatching { CityPayload.manifest(fresh) }.isSuccess) {
                runCatching { write(File(dir, MANIFEST), fresh.toByteArray()); write(File(dir, MANIFEST_BASE), base.toByteArray()) }
                fresh
            } else runCatching {
                if (File(dir, MANIFEST_BASE).readText() == base) File(dir, MANIFEST).readText() else null
            }.getOrNull()?.also { log("manifest: the copy on the device") }
            if (!closed) post(Runnable { done(raw) })
        }
    }

    /** The chunk if it is on the device (and marks it used), else null; never touches the network. Main thread. */
    fun cached(key: String, hash: String): CityLoaded? {
        val name = "$key.$hash"
        synchronized(this) { val entry = entries[name] ?: return null; entry.used = ++clock }
        return runCatching { load(name, hash) }.getOrElse { drop(name); null }
    }

    /** Downloads the chunk unless it is on the device or already coming; [done] gets it, or null on any failure. */
    fun fetch(base: String, key: String, hash: String, done: (CityLoaded?) -> Unit) {
        val name = "$key.$hash"
        if (!inFlight.add(name)) return
        io.execute {
            val loaded = runCatching {
                // On the device and whole: done. Broken (the system cleared part of the cache dir): fetched again.
                if (synchronized(this) { entries[name] } != null) runCatching { load(name, hash) }.onSuccess { return@runCatching it }.onFailure { drop(name) }
                val started = System.nanoTime()
                val wire = read(CityPayload.chunkUrl(base, key, hash), CityPayload.MAX_CHUNK_BYTES)
                val raw = gunzip(wire)
                require(sha256(raw).startsWith(hash)) { "hash mismatch" }
                val (chunk, tile, gear) = CityPayload.unpack(raw)
                require(chunk.key == key) { "key mismatch" }
                if (tile.isNotEmpty()) write(File(dir, "$name.tile.glb"), tile)
                if (gear.isNotEmpty()) write(File(dir, "$name.gear.glb"), gear)
                write(File(dir, "$name.json"), raw.copyOfRange(8, 8 + headerLength(raw)))
                synchronized(this) { entries[name] = Entry(name, sizeOf(name), ++clock) }
                log("chunk $key wire=${wire.size} raw=${raw.size} ms=${(System.nanoTime() - started) / 1_000_000}")
                trim()
                load(name, hash)
            }.onFailure { log("chunk $key: ${it.message}") }.getOrNull()
            if (!closed) post(Runnable { inFlight.remove(name); done(loaded) })
        }
    }

    fun close() { closed = true }

    private fun load(name: String, hash: String): CityLoaded {
        val chunk = CityPayload.header(File(dir, "$name.json").readText())
        fun file(kind: String, size: Int) = File(dir, "$name.$kind.glb").takeIf { size > 0 }?.also { require(it.length() == size.toLong()) }
        return CityLoaded(hash, chunk, file("tile", chunk.tileBytes), file("gear", chunk.gearBytes))
    }

    /** Forgets a chunk and deletes its files (header first, as trim()). */
    private fun drop(name: String) {
        synchronized(this) { entries.remove(name) }
        for (suffix in listOf(".json", ".tile.glb", ".gear.glb")) File(dir, name + suffix).delete()
        log("dropped broken $name")
    }

    /** Least recently used first, never a pinned chunk, until the cache fits its budget. */
    private fun trim() {
        val drop = synchronized(this) {
            var total = entries.values.sumOf { it.bytes }
            val out = mutableListOf<String>()
            for (e in entries.values.sortedBy { it.used }) {
                if (total <= budgetBytes) break
                if (e.name in pinned) continue
                total -= e.bytes; out += e.name
            }
            out.forEach { entries.remove(it) }
            out
        }
        for (name in drop) {
            File(dir, "$name.json").delete() // First: without it the rest is an interrupted write, cleared on the next start.
            File(dir, "$name.tile.glb").delete(); File(dir, "$name.gear.glb").delete()
        }
        if (drop.isNotEmpty()) log("evicted ${drop.size} chunks")
    }

    companion object {
        const val MANIFEST = "manifest.json"
        const val MANIFEST_BASE = "manifest.base"
        private const val TIMEOUT_MS = 15_000

        /** Reads a URL (https, or file:// for local test data) up to [limit] bytes; asks for gzip and leaves it as sent. */
        fun read(url: String, limit: Int): ByteArray {
            val uri = URI(url)
            val stream: InputStream = when (uri.scheme) {
                "file" -> File(uri).inputStream()
                "https", "http" -> (uri.toURL().openConnection() as HttpURLConnection).run {
                    connectTimeout = TIMEOUT_MS; readTimeout = TIMEOUT_MS
                    setRequestProperty("Accept-Encoding", "gzip") // Explicit, so the body arrives as sent and gunzip() decides.
                    if (responseCode != 200) { disconnect(); error("HTTP $responseCode") }
                    inputStream
                }
                else -> error("unsupported scheme")
            }
            return stream.use { input ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buf); if (n < 0) break
                    out.write(buf, 0, n); require(out.size() <= limit) { "too large" }
                }
                out.toByteArray()
            }
        }
        /** Undoes the chunk file's own gzip and, if the CDN compressed it once more, that too. */
        fun gunzip(bytes: ByteArray): ByteArray {
            var data = bytes
            repeat(2) {
                if (data.size < 2 || data[0] != 0x1f.toByte() || data[1] != 0x8b.toByte()) return data
                data = GZIPInputStream(ByteArrayInputStream(data)).use { input ->
                    val out = ByteArrayOutputStream(); val buf = ByteArray(64 * 1024)
                    while (true) { val n = input.read(buf); if (n < 0) break; out.write(buf, 0, n); require(out.size() <= 4 * CityPayload.MAX_CHUNK_BYTES) }
                    out.toByteArray()
                }
            }
            return data
        }
        fun sha256(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        private fun headerLength(raw: ByteArray) = (raw[4].toInt() and 0xff) or ((raw[5].toInt() and 0xff) shl 8) or
            ((raw[6].toInt() and 0xff) shl 16) or ((raw[7].toInt() and 0xff) shl 24)
        /** Write then rename, so a file is never seen half written. */
        private fun write(file: File, bytes: ByteArray) {
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeBytes(bytes)
            require(tmp.renameTo(file)) { "rename ${file.name}" }
        }
    }
}
