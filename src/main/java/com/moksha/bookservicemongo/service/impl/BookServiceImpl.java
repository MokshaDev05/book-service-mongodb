package com.moksha.bookservicemongo.service.impl;

import com.moksha.bookservicemongo.dto.BookRequest;
import com.moksha.bookservicemongo.dto.BookResponse;
import com.moksha.bookservicemongo.exception.BookNotFoundException;
import com.moksha.bookservicemongo.exception.DuplicateIsbnException;
import com.moksha.bookservicemongo.model.Book;
import com.moksha.bookservicemongo.repository.BookRepository;
import com.moksha.bookservicemongo.service.BookService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
@RequiredArgsConstructor
@Slf4j
public class BookServiceImpl implements BookService {

    private final BookRepository bookRepository;

    @Override
    public BookResponse create(BookRequest request) {
        log.info("Creating book with ISBN: {}", request.getIsbn());
        if (bookRepository.existsByIsbn(request.getIsbn())) {
            throw new DuplicateIsbnException(request.getIsbn());
        }
        return toResponse(bookRepository.save(toDocument(request)));
    }

    @Override
    public BookResponse getById(String id) {
        log.info("Fetching book with id: {}", id);
        return toResponse(findOrThrow(id));
    }

    @Override
    public List<BookResponse> getAll() {
        log.info("Fetching all books");
        return bookRepository.findAll().stream().map(this::toResponse).toList();
    }

    @Override
    public BookResponse update(String id, BookRequest request) {
        log.info("Updating book with id: {}", id);
        Book book = findOrThrow(id);
        if (bookRepository.existsByIsbnAndIdNot(request.getIsbn(), id)) {
            throw new DuplicateIsbnException(request.getIsbn());
        }
        book.setTitle(request.getTitle());
        book.setAuthor(request.getAuthor());
        book.setIsbn(request.getIsbn());
        book.setPrice(request.getPrice());
        book.setPublishedYear(request.getPublishedYear());
        return toResponse(bookRepository.save(book));
    }

    @Override
    public void delete(String id) {
        log.info("Deleting book with id: {}", id);
        if (!bookRepository.existsById(id)) {
            throw new BookNotFoundException(id);
        }
        bookRepository.deleteById(id);
    }

    private Book findOrThrow(String id) {
        return bookRepository.findById(id)
                .orElseThrow(() -> new BookNotFoundException(id));
    }

    private Book toDocument(BookRequest request) {
        return Book.builder()
                .title(request.getTitle())
                .author(request.getAuthor())
                .isbn(request.getIsbn())
                .price(request.getPrice())
                .publishedYear(request.getPublishedYear())
                .build();
    }

    private BookResponse toResponse(Book book) {
        return BookResponse.builder()
                .id(book.getId())
                .title(book.getTitle())
                .author(book.getAuthor())
                .isbn(book.getIsbn())
                .price(book.getPrice())
                .publishedYear(book.getPublishedYear())
                .createdAt(book.getCreatedAt())
                .updatedAt(book.getUpdatedAt())
                .build();
    }
}
