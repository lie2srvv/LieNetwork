package com.follow.clash.plugins

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StagedUpdatePolicyTest {
    @Test fun onlyNewerNumericReleaseNamesAreAccepted() {
        assertTrue(StagedAppUpdate.newer("1.10.0","1.9.9"))
        assertTrue(StagedAppUpdate.newer("1.4.4","1.4.3"))
        for (invalid in listOf("1.4.3","1.4.2","../2.0.0","1.4.4?q","1.4.4+1","9999999.0.0")) {
            assertFalse(StagedAppUpdate.newer(invalid,"1.4.3"))
        }
    }

    @Test fun rejectsAnUnusableOrUntrustedApk() {
        fun reject(pkg: String = "app", signer: Set<String> = setOf("cert"), code: Long = 8021,
                   name: String = "1.4.4", abi: Boolean = true): String? =
            StagedAppUpdate.rejectArchive("app", setOf("cert"), 8020, "1.4.4",pkg,signer,code,name,abi)
        assertEquals(null,reject())
        assertEquals("package",reject(pkg="other"))
        assertEquals("signer",reject(signer=emptySet()))
        assertEquals("signer",reject(signer=setOf("wrong")))
        assertEquals("version",reject(code=8020))
        assertEquals("version",reject(code=4020))
        assertEquals("version",reject(name="2.0.0"))
        assertEquals("abi",reject(abi=false))
    }
}
