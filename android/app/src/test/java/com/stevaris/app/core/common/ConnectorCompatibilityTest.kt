package com.stevaris.app.core.common

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Direct port of `StevarisTests/ConnectorCompatibilityTests.swift`.
 *
 * NOTE on one deliberate deviation: the iOS test suite's
 * `testUnknownStationConnectorTypeCountsAsMismatchCandidate` asserts that a
 * `nil` station connector type IS a mismatch, but the actual
 * `ConnectorCompatibility.isMismatched` implementation it's testing
 * contains `guard let type else { return true }` inside its `contains`
 * predicate -- i.e. a `nil` type is treated as a trivial MATCH (not a
 * mismatch), consistent with that file's own doc comment ("under-flagging
 * a real mismatch is far cheaper than a false incompatible"). That iOS
 * test therefore appears to assert the opposite of what its own
 * implementation does. This port follows the IMPLEMENTATION (and its doc
 * comment's stated intent), not that one test case -- see
 * `testUnknownStationConnectorTypeIsNotAMismatch` below. Flagging this
 * explicitly rather than silently carrying a mismatched assumption
 * forward; worth a quick confirmation with whoever owns the iOS test
 * suite about which side is the actual bug.
 */
class ConnectorCompatibilityTest {

    @Test
    fun `no vehicle connector type is never mismatched`() {
        assertFalse(ConnectorCompatibility.isMismatched(null, listOf("CCS")))
    }

    @Test
    fun `empty station connectors is never mismatched`() {
        assertFalse(ConnectorCompatibility.isMismatched("Type2", emptyList()))
    }

    @Test
    fun `matching connector type is not mismatched`() {
        assertFalse(ConnectorCompatibility.isMismatched("Type2", listOf("Type2", "CCS")))
    }

    @Test
    fun `match is case insensitive`() {
        assertFalse(ConnectorCompatibility.isMismatched("type2", listOf("Type2")))
    }

    @Test
    fun `no overlap is mismatched`() {
        assertTrue(ConnectorCompatibility.isMismatched("Type1", listOf("Type2", "CCS")))
    }

    @Test
    fun `unknown station connector type is not a mismatch`() {
        // See the class doc comment above -- this intentionally diverges
        // from the iOS test suite's corresponding (seemingly inverted)
        // assertion, to match the actual ported implementation.
        assertFalse(ConnectorCompatibility.isMismatched("Type2", listOf(null)))
    }
}
