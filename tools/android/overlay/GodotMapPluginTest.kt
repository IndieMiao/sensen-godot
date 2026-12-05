package com.sensen.map

import java.util.Locale
import android.graphics.PixelFormat
import android.view.WindowManager
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class GodotMapPluginTest {
    @Test
    fun mapLabelsFollowTheSelectedLanguageAndDefaultToChinese() {
        assertEquals(Locale.ENGLISH, GodotMapPlugin.mapLabelLocale("en"))
        assertEquals(Locale.SIMPLIFIED_CHINESE, GodotMapPlugin.mapLabelLocale("zh_CN"))
        assertEquals(Locale.SIMPLIFIED_CHINESE, GodotMapPlugin.mapLabelLocale(""))
    }

    @Test
    fun debugStressExtraAddsOnlyTheGodotUserArgument() {
        assertEquals(
            listOf("++", "--qa-scene=stress"),
            GodotMapPlugin.qaCommandLine(debuggable = true, scene = "stress"),
        )
    }

    @Test
    fun releaseBuildIgnoresStressExtra() {
        assertEquals(
            emptyList(),
            GodotMapPlugin.qaCommandLine(debuggable = false, scene = "stress"),
        )
    }

    @Test
    fun debugBuildIgnoresMissingOrNonExactSceneValues() {
        for (scene in listOf<String?>(null, "", "Stress", "dressing", " stress", "stress ")) {
            assertEquals(
                emptyList(),
                GodotMapPlugin.qaCommandLine(debuggable = true, scene = scene),
                "Unexpected QA command line for scene=$scene",
            )
        }
    }
    @Test fun hideCoversBackgroundThenHidesViewBeforeStoppingRender() {
        val events = mutableListOf<String>()
        val p = NativeMapPresentation({ events.add("background:$it") }, { events.add("visible:$it") }, { events.add("render:$it") })
        val green = NativeMapPresentation.opaqueRgb("#E7F0DF")!!
        p.apply(true, true, green); events.clear()
        p.apply(false, true, green)
        assertEquals(listOf("background:$green", "visible:false", "render:false"), events)
        events.clear(); p.apply(false, false, green); p.apply(false, true, green)
        assertEquals(listOf("background:$green", "visible:false", "background:$green", "visible:false"), events)
    }
    @Test fun returnStartsMapThenShowsItAndClearsOpaqueBackdrop() {
        val events = mutableListOf<String>()
        val p = NativeMapPresentation({ events.add("background:$it") }, { events.add("visible:$it") }, { events.add("render:$it") })
        p.apply(false, true, -1); events.clear()
        p.apply(true, true, -1)
        assertEquals(listOf("render:true", "visible:true", "background:0"), events)
    }
    @Test fun mapRequestedWhileBackgroundedStaysHiddenUntilResume() {
        val events = mutableListOf<String>()
        val p = NativeMapPresentation({ events.add("background:$it") }, { events.add("visible:$it") }, { events.add("render:$it") })
        p.apply(true, false, -1)
        assertEquals(listOf("background:-1", "visible:false", "render:false"), events)
        events.clear(); p.apply(true, true, -1)
        assertEquals(listOf("render:true", "visible:true", "background:0"), events)
    }
    @Test fun hiddenColorChangeAndRepeatedHideDoNotRestartRenderer() {
        val events = mutableListOf<String>()
        val p = NativeMapPresentation({ events.add("background:$it") }, { events.add("visible:$it") }, { events.add("render:$it") })
        p.apply(false, true, -1); events.clear()
        val green = NativeMapPresentation.opaqueRgb("#e7f0df")!!
        p.apply(false, true, green)
        assertEquals(listOf("background:$green", "visible:false"), events)
    }
    @Test fun occlusionColorNeverAcceptsTransparentOrMalformedInput() {
        assertEquals(0xffe7f0df.toInt(), NativeMapPresentation.opaqueRgb("#E7F0DF"))
        for (raw in listOf("", "transparent", "#00E7F0DF", "#FFF", " E7F0DF", "#GG0000")) assertNull(NativeMapPresentation.opaqueRgb(raw))
    }
    @Test fun surfaceModeUsesRgbxWithoutReducingColorDepthAndRestoresTransparency() {
        val mode = NativeGodotSurfaceMode()
        assertEquals(PixelFormat.TRANSLUCENT, mode.format())
        mode.request(true)
        assertEquals(PixelFormat.RGBX_8888, mode.format())
        assertEquals(2, mode.format()) // Never PixelFormat.OPAQUE (-1), mapped by Android to RGB565.
        mode.request(false)
        assertEquals(PixelFormat.TRANSLUCENT, mode.format())
    }
    @Test fun queuedTransitionReadsLatestModeInsteadOfCapturedOldMode() {
        val mode = NativeGodotSurfaceMode()
        val queue = mutableListOf<() -> Int>()
        mode.request(true); queue.add { mode.format() }
        mode.request(false); queue.add { mode.format() }
        mode.request(true); queue.add { mode.format() }
        assertEquals(listOf(2, 2, 2), queue.map { it() })
        assertEquals(7L, mode.snapshot())
    }
    @Test fun surfaceRecreationAndForegroundDoNotInventNewMode() {
        val mode = NativeGodotSurfaceMode()
        mode.request(true)
        val before = mode.snapshot()
        repeat(3) { assertEquals(PixelFormat.RGBX_8888, mode.format()) }
        assertEquals(before, mode.snapshot())
        mode.request(false)
        repeat(3) { assertEquals(PixelFormat.TRANSLUCENT, mode.format()) }
    }
    @Test fun compositeAlphaIsOneWhenNothingDimsTheGodotPicture() {
        assertEquals(1f, GodotComposition.product(listOf(1f, 1f, 1f, 1f, 1f)))
        assertEquals(1f, GodotComposition.product(emptyList()))
    }
    @Test fun compositeAlphaMultipliesEveryLevelLikeTheDimmedPier() {
        // C-450: the dimmed pier was the whole frame times 0.70; one level at 0.7 anywhere in the chain shows it.
        assertEquals(0.7, GodotComposition.rounded(GodotComposition.product(listOf(1f, 0.7f, 1f))))
        assertEquals(0.49, GodotComposition.rounded(GodotComposition.product(listOf(0.7f, 1f, 0.7f))))
        assertEquals(0.0, GodotComposition.rounded(GodotComposition.product(listOf(1f, 0f))))
        assertEquals(1.0, GodotComposition.rounded(GodotComposition.product(listOf(1.5f, 1f))))
    }
    @Test fun eachViewLevelIsOneShortLine() {
        assertEquals("GodotVulkanRenderView alpha=1.0 transition=1.0 visibility=0 shown=true layer=0",
            GodotComposition.level("GodotVulkanRenderView", 1f, 1f, 0, true, 0))
        assertEquals("FrameLayout alpha=0.7 transition=1.0 visibility=4 shown=false layer=2",
            GodotComposition.level("FrameLayout", 0.69999f, 1f, 4, false, 2))
    }
    @Test fun dimBehindReadsOnlyItsWindowFlag() {
        assertFalse(GodotComposition.dimBehind(0))
        assertFalse(GodotComposition.dimBehind(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON))
        assertTrue(GodotComposition.dimBehind(WindowManager.LayoutParams.FLAG_DIM_BEHIND))
        assertTrue(GodotComposition.dimBehind(WindowManager.LayoutParams.FLAG_DIM_BEHIND or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON))
    }
}
