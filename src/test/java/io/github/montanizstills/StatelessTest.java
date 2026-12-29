package io.github.montanizstills;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;

import javax.sql.DataSource;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.stream.Collectors;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

// SWM-147: the service stays stateless until a trigger card (SWM-58, 64, 220 or 265) needs storage.
// That card changes this test and the README's storage section together with the database it adds.
@SpringBootTest
public class StatelessTest {
    @Autowired
    private DataSource dataSource;

    @Test
    void databaseIsInMemoryOnly() throws Exception {
        try (Connection connection = dataSource.getConnection()) {
            String url = connection.getMetaData().getURL();
            assertTrue(url.startsWith("jdbc:h2:mem:"), "Persistent datasource configured: " + url);
        }
    }

    @Test
    void onlyTheH2DriverIsOnTheClasspath() {
        List<String> drivers = DriverManager.drivers().map(d -> d.getClass().getName()).collect(Collectors.toList());
        assertEquals(List.of("org.h2.Driver"), drivers);
    }
}
