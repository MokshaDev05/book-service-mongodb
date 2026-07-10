package com.moksha.bookservicemongo.service;

import com.moksha.bookservicemongo.dto.BookRequest;
import com.moksha.bookservicemongo.dto.BookResponse;

import java.util.List;

public interface BookService {
    BookResponse create(BookRequest request);
    BookResponse getById(String id);
    List<BookResponse> getAll();
    BookResponse update(String id, BookRequest request);
    void delete(String id);
}
