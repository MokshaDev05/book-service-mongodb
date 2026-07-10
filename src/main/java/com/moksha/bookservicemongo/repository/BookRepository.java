package com.moksha.bookservicemongo.repository;

import com.moksha.bookservicemongo.model.Book;
import org.springframework.data.mongodb.repository.MongoRepository;
import org.springframework.stereotype.Repository;

import java.util.Optional;

@Repository
public interface BookRepository extends MongoRepository<Book, String> {
    boolean existsByIsbn(String isbn);
    boolean existsByIsbnAndIdNot(String isbn, String id);
    Optional<Book> findByIsbn(String isbn);
}
