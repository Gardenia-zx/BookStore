package lab.bookstore.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationRunner;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import lab.bookstore.service.StockService;

@Configuration
public class InventoryBootstrap {
    @Bean
    ApplicationRunner initializeInventory(StockService stock,@Value("${bookstore.inventory.min-stock-qty}") int min) {
        return args->stock.initialize(min);
    }
}
