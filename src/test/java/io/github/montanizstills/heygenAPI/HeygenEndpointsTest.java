package io.github.montanizstills.heygenAPI;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

public class HeygenEndpointsTest {
    @Test
    void realHeygenUnlessOverridden() {
        for (String unset : new String[]{null, "", " "}) {
            assertEquals("https://api.heygen.com/v3", HeygenEndpoints.baseUrl(unset));
        }
    }

    @Test
    void overrideWorksWithOrWithoutTrailingSlash() {
        assertEquals("http://localhost:8091", HeygenEndpoints.baseUrl("http://localhost:8091"));
        assertEquals("http://localhost:8091", HeygenEndpoints.baseUrl(" http://localhost:8091/ "));
    }
}
