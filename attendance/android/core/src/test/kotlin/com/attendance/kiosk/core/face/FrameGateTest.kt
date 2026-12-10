package com.attendance.kiosk.core.face

import com.attendance.kiosk.core.face
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs

class FrameGateTest {
    private fun guidance(r: FrameGateResult) = assertIs<FrameGateResult.Rejected>(r).guidance

    @Test
    fun `no confident face asks to position the face`() {
        assertEquals(Guidance.POSITION_FACE, guidance(FrameGate.check(emptyList(), 80f, 0.8f)))
        assertEquals(Guidance.POSITION_FACE, guidance(FrameGate.check(listOf(face(score = 0.5f)), 80f, 0.8f)))
    }

    @Test
    fun `two faces at a similar distance are refused`() {
        assertEquals(Guidance.ONE_PERSON_ONLY, guidance(FrameGate.check(listOf(face(x = 50f), face(x = 400f)), 80f)))
        // 1.4× wider is not enough (area 1.96× < 2.25×).
        assertEquals(Guidance.ONE_PERSON_ONLY, guidance(FrameGate.check(listOf(face(size = 140f), face(x = 400f, size = 196f)), 80f)))
    }

    @Test
    fun `the clearly closest face is used and background faces are ignored`() {
        val near = face(x = 300f, size = 240f)
        val far = face(x = 20f, size = 160f) // exactly 1.5× narrower → area ratio 2.25
        assertEquals(near, assertIs<FrameGateResult.Usable>(FrameGate.check(listOf(far, near), 80f)).face)
        // Order of detections does not matter.
        assertEquals(near, assertIs<FrameGateResult.Usable>(FrameGate.check(listOf(near, far, face(x = 500f, size = 90f)), 80f)).face)
    }

    @Test
    fun `low-confidence detections never count as a second face`() {
        val near = face(size = 160f)
        assertEquals(near, assertIs<FrameGateResult.Usable>(FrameGate.check(listOf(near, face(x = 400f, size = 160f, score = 0.6f)), 80f, 0.8f)).face)
    }

    @Test
    fun `the main face must still be large enough`() {
        assertEquals(Guidance.COME_CLOSER, guidance(FrameGate.check(listOf(face(size = 79f), face(x = 400f, size = 40f)), 80f)))
    }
}
