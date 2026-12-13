package lab.bookstore.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationRunner;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import lab.bookstore.service.AccountService;

@Configuration
public class StaffBootstrap {
    @Bean
    ApplicationRunner initializeStaff(AccountService accounts,
            @Value("${bookstore.bootstrap.staff-login}") String login,
            @Value("${bookstore.bootstrap.staff-password}") String password) {
        return args -> accounts.bootstrap(login, password);
    }
}

