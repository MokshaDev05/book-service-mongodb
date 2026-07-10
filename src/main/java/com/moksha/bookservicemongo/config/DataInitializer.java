package com.moksha.bookservicemongo.config;

import com.moksha.bookservicemongo.model.Book;
import com.moksha.bookservicemongo.repository.BookRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.CommandLineRunner;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;

import java.math.BigDecimal;
import java.util.List;

@Configuration
@RequiredArgsConstructor
@Slf4j
public class DataInitializer {

    @Bean
    @Profile("!test")
    public CommandLineRunner seedData(BookRepository bookRepository) {
        return args -> {
            if (bookRepository.count() > 0) return;

            bookRepository.saveAll(List.of(
                    Book.builder().title("Clean Code").author("Robert C. Martin")
                            .isbn("9780132350884").price(new BigDecimal("39.99")).publishedYear(2008).build(),
                    Book.builder().title("The Pragmatic Programmer").author("David Thomas")
                            .isbn("9780135957059").price(new BigDecimal("49.99")).publishedYear(2019).build(),
                    Book.builder().title("Effective Java").author("Joshua Bloch")
                            .isbn("9780134685991").price(new BigDecimal("44.99")).publishedYear(2018).build()
            ));
            log.info("Seeded {} books into MongoDB", bookRepository.count());
        };
    }
}
