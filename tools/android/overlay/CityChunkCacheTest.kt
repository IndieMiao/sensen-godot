package com.sensen.map

import java.io.ByteArrayOutputStream
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.zip.GZIPOutputStream
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class CityChunkCacheTest {
    private val dir: File = Files.createTempDirectory("city-cache").toFile()
    private val served: File = Files.createTempDirectory("city-served").toFile().also { File(it, "c").mkdirs() }
    private val io = Executors.newSingleThreadExecutor()
    private val logs = mutableListOf<String>()
    /** Per path: extra gzip by the "CDN" (Content-Encoding: gzip) or a status. */
    private val cdnGzip = mutableSetOf<String>()
    private val status = mutableMapOf<String, Int>()
    /** A tiny HTTP/1.0 server for the tests (the JDK's HttpServer is not on the Android unit-test classpath). */
    private val server = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"))
    private val serving = Thread {
        while (!server.isClosed) {
            val socket = runCatching { server.accept() }.getOrNull() ?: break
            socket.use { s ->
                val reader = s.getInputStream().bufferedReader(Charsets.ISO_8859_1)
                val path = reader.readLine().orEmpty().split(" ").getOrElse(1) { "/" }.removePrefix("/")
                val headers = generateSequence { reader.readLine()?.takeIf { it.isNotEmpty() } }.toList()
                val file = File(served, path)
                val code = status[path] ?: if (file.isFile) 200 else 404
                var body = if (code == 200) file.readBytes() else ByteArray(0)
                val extra = StringBuilder()
                if (path in cdnGzip && headers.any { it.lowercase().startsWith("accept-encoding:") && "gzip" in it }) {
                    body = gzip(body); extra.append("Content-Encoding: gzip\r\n")
                }
                s.getOutputStream().apply {
                    write("HTTP/1.0 $code X\r\nContent-Length: ${body.size}\r\n$extra\r\n".toByteArray(Charsets.ISO_8859_1)); write(body); flush()
                }
            }
        }
    }.apply { isDaemon = true; start() }
    private val base = "http://127.0.0.1:${server.localPort}/"

    @AfterTest fun tearDown() { server.close(); io.shutdownNow(); dir.deleteRecursively(); served.deleteRecursively() }

    private fun gzip(bytes: ByteArray) = ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(bytes) } }.toByteArray()
    /** A chunk file as tools/city3d/city.mjs writes it; returns its hash. */
    private fun chunk(key: String, tile: Int, gear: Int = 0, parcels: List<String> = listOf("p-1")): String {
        val header = """{"format":1,"key":"$key","parcels":${parcels.joinToString(",", "[", "]") { "\"$it\"" }},"excluded":[],"tops":{},"trees":[[-122.4,37.8,0.5,1,10]],"lamps":[],"tile":$tile,"gear":$gear}""".toByteArray()
        val raw = ByteArrayOutputStream().apply {
            write("C3D1".toByteArray()); write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(header.size).array())
            write(header); write(ByteArray(tile) { 7 }); write(ByteArray(gear) { 9 })
        }.toByteArray()
        val hash = CityChunkCache.sha256(raw).take(16)
        File(served, "c/$key.$hash.bin").writeBytes(gzip(raw))
        return hash
    }
    private fun cache(budget: Long = 1L shl 30) = CityChunkCache(dir, budget, io, { it.run() }) { synchronized(logs) { logs += it } }
    private fun fetch(cache: CityChunkCache, key: String, hash: String, from: String = base): CityLoaded? {
        val done = CountDownLatch(1); var result: CityLoaded? = null
        cache.fetch(from, key, hash) { result = it; done.countDown() }
        assertTrue(done.await(10, TimeUnit.SECONDS))
        return result
    }
    private fun manifest(cache: CityChunkCache, from: String = base): String? {
        val done = CountDownLatch(1); var result: String? = null
        cache.manifest(from) { result = it; done.countDown() }
        assertTrue(done.await(10, TimeUnit.SECONDS))
        return result
    }
    private val manifestJson = """{"format":1,"origin":[-122.435177,37.7719954],"chunk_m":150,"chunks":{}}"""

    @Test fun aChunkIsDownloadedCheckedAndKept() {
        val hash = chunk("0_0", tile = 300, gear = 40)
        val store = cache()
        assertNull(store.cached("0_0", hash))
        val loaded = assertNotNull(fetch(store, "0_0", hash))
        assertEquals(300L, loaded.tile!!.length()); assertEquals(40L, loaded.gear!!.length())
        assertTrue(ByteArray(300) { 7 }.contentEquals(loaded.tile!!.readBytes()))
        assertEquals(1, loaded.chunk.trees.size)
        File(served, "c/0_0.$hash.bin").delete() // From now on only the device has it.
        assertNotNull(store.cached("0_0", hash))
        assertNotNull(fetch(cache(), "0_0", hash), "a new cache (the next app start) finds it on disk")
        assertTrue(logs.any { it.startsWith("chunk 0_0 wire=") })
    }

    @Test fun theCdnCompressingTooChangesNothing() {
        val hash = chunk("1_0", tile = 500)
        cdnGzip += "c/1_0.$hash.bin"
        assertEquals(500L, fetch(cache(), "1_0", hash)!!.tile!!.length())
    }

    @Test fun aWrongOrMissingChunkIsNotDrawn() {
        val hash = chunk("2_0", tile = 100)
        File(served, "c/2_0.$hash.bin").renameTo(File(served, "c/2_0.0000000000000000.bin"))
        assertNull(fetch(cache(), "2_0", "0000000000000000"), "content that does not match its hash")
        assertNull(fetch(cache(), "3_0", "1111111111111111"), "404")
        status["c/4_0.2222222222222222.bin"] = 500
        assertNull(fetch(cache(), "4_0", "2222222222222222"), "server error")
        assertNull(fetch(cache(), "2_0", hash, "http://127.0.0.1:1/"), "offline")
        assertTrue(dir.listFiles().orEmpty().none { it.name.endsWith(".glb") }, "nothing half-written stays")
    }

    @Test fun aChunkBrokenOnTheDeviceIsFetchedAgain() {
        val hash = chunk("6_0", tile = 300)
        val store = cache()
        assertNotNull(fetch(store, "6_0", hash))
        File(dir, "6_0.$hash.tile.glb").delete() // The system cleared part of the cache directory.
        assertEquals(300L, fetch(store, "6_0", hash)!!.tile!!.length())
        File(dir, "6_0.$hash.tile.glb").writeBytes(ByteArray(10))
        assertNull(store.cached("6_0", hash), "a truncated file is not drawn")
        assertEquals(300L, fetch(store, "6_0", hash)!!.tile!!.length(), "and comes again")
    }

    @Test fun leastRecentlyUsedGoesFirstButNeverAChunkInUse() {
        val a = chunk("0_0", tile = 4000); val b = chunk("1_0", tile = 4000); val c = chunk("2_0", tile = 4000)
        val store = cache(budget = 9000)
        assertNotNull(fetch(store, "0_0", a)); assertNotNull(fetch(store, "1_0", b))
        store.pin(listOf("0_0.$a"))
        assertNotNull(fetch(store, "2_0", c))
        assertNotNull(store.cached("0_0", a), "pinned: kept although least recently used")
        assertNull(store.cached("1_0", b), "evicted")
        assertNotNull(store.cached("2_0", c))
        assertTrue(store.bytes <= 9000)
        assertFalse(File(dir, "1_0.$b.tile.glb").exists())
    }

    @Test fun theManifestFallsBackToTheLastCopyFromTheSameAddress() {
        val store = cache()
        assertNull(manifest(store), "nothing served, nothing kept")
        File(served, "manifest.json").writeText(manifestJson)
        cdnGzip += "manifest.json"
        assertEquals(manifestJson, manifest(store))
        File(served, "manifest.json").delete()
        assertEquals(manifestJson, manifest(store), "offline: the copy on the device")
        assertNull(manifest(store, "http://127.0.0.1:1/other/"), "not for another address")
        File(served, "manifest.json").writeText("""{"format":9}""")
        assertEquals(manifestJson, manifest(store), "a bad manifest does not replace the good copy")
    }

    @Test fun localTestDataReadsFromFiles() {
        val hash = chunk("5_5", tile = 64)
        File(served, "manifest.json").writeText(manifestJson)
        val local = "file://${served.absolutePath}/"
        val store = cache()
        assertEquals(manifestJson, manifest(store, local))
        assertEquals(64L, fetch(store, "5_5", hash, local)!!.tile!!.length())
    }
}
