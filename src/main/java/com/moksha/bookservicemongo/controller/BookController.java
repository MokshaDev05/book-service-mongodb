package com.moksha.bookservicemongo.controller;

import com.moksha.bookservicemongo.dto.ApiResponse;
import com.moksha.bookservicemongo.dto.BookRequest;
import com.moksha.bookservicemongo.dto.BookResponse;
import com.moksha.bookservicemongo.service.BookService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/v1/books")
@RequiredArgsConstructor
public class BookController {

    private final BookService bookService;

    @PostMapping
    public ResponseEntity<ApiResponse<BookResponse>> create(@Valid @RequestBody BookRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ApiResponse.success("Book created successfully", bookService.create(request)));
    }

    @GetMapping("/{id}")
    public ResponseEntity<ApiResponse<BookResponse>> getById(@PathVariable String id) {
        return ResponseEntity.ok(ApiResponse.success(bookService.getById(id)));
    }

    @GetMapping
    public ResponseEntity<ApiResponse<List<BookResponse>>> getAll() {
        return ResponseEntity.ok(ApiResponse.success(bookService.getAll()));
    }

    @PutMapping("/{id}")
    public ResponseEntity<ApiResponse<BookResponse>> update(
            @PathVariable String id,
            @Valid @RequestBody BookRequest request) {
        return ResponseEntity.ok(ApiResponse.success("Book updated successfully", bookService.update(id, request)));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<ApiResponse<Void>> delete(@PathVariable String id) {
        bookService.delete(id);
        return ResponseEntity.ok(ApiResponse.success("Book deleted successfully", null));
    }
}
