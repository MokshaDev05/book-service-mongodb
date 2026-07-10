package com.moksha.bookservicemongo;

import com.moksha.bookservicemongo.dto.BookRequest;
import com.moksha.bookservicemongo.dto.BookResponse;
import com.moksha.bookservicemongo.exception.BookNotFoundException;
import com.moksha.bookservicemongo.exception.DuplicateIsbnException;
import com.moksha.bookservicemongo.repository.BookRepository;
import com.moksha.bookservicemongo.service.BookService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.testcontainers.containers.MongoDBContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.math.BigDecimal;
import java.util.List;

import static org.assertj.core.api.Assertions.*;

@SpringBootTest
@Testcontainers
class BookServiceApplicationTests {

    @Container
    @ServiceConnection
    static MongoDBContainer mongodb = new MongoDBContainer("mongo:7");

    @Autowired
    private BookService bookService;

    @Autowired
    private BookRepository bookRepository;

    private BookRequest sampleRequest;

    @BeforeEach
    void setUp() {
        bookRepository.deleteAll();
        sampleRequest = BookRequest.builder()
                .title("Test Book")
                .author("Test Author")
                .isbn("9780132350884")
                .price(new BigDecimal("29.99"))
                .publishedYear(2023)
                .build();
    }

    @Test
    void contextLoads() {}

    @Test
    void shouldCreateBook() {
        BookResponse response = bookService.create(sampleRequest);
        assertThat(response.getId()).isNotNull();
        assertThat(response.getTitle()).isEqualTo("Test Book");
        assertThat(response.getIsbn()).isEqualTo("9780132350884");
    }

    @Test
    void shouldThrowOnDuplicateIsbn() {
        bookService.create(sampleRequest);
        assertThatThrownBy(() -> bookService.create(sampleRequest))
                .isInstanceOf(DuplicateIsbnException.class);
    }

    @Test
    void shouldGetBookById() {
        BookResponse created = bookService.create(sampleRequest);
        BookResponse found = bookService.getById(created.getId());
        assertThat(found.getId()).isEqualTo(created.getId());
    }

    @Test
    void shouldThrowWhenBookNotFound() {
        assertThatThrownBy(() -> bookService.getById("000000000000000000000000"))
                .isInstanceOf(BookNotFoundException.class);
    }

    @Test
    void shouldGetAllBooks() {
        bookService.create(sampleRequest);
        List<BookResponse> books = bookService.getAll();
        assertThat(books).hasSize(1);
    }

    @Test
    void shouldUpdateBook() {
        BookResponse created = bookService.create(sampleRequest);
        sampleRequest.setTitle("Updated Title");
        BookResponse updated = bookService.update(created.getId(), sampleRequest);
        assertThat(updated.getTitle()).isEqualTo("Updated Title");
    }

    @Test
    void shouldDeleteBook() {
        BookResponse created = bookService.create(sampleRequest);
        bookService.delete(created.getId());
        assertThat(bookRepository.findById(created.getId())).isEmpty();
    }
}
