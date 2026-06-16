import os
from flask import Flask, jsonify, request
from flask_cors import CORS


def create_app():
    app = Flask(__name__)
    CORS(app)

    app.config['SECRET_KEY'] = os.environ.get('SECRET_KEY', 'dev-secret-key')

    BOOKS = [
        {'id': 1, 'title': 'Introduction to Algorithms', 'author': 'Cormen et al.', 'isbn': '978-0-262-03384-8', 'available': True},
        {'id': 2, 'title': 'Clean Code', 'author': 'Robert C. Martin', 'isbn': '978-0-13-235088-4', 'available': True},
        {'id': 3, 'title': 'Design Patterns', 'author': 'Gang of Four', 'isbn': '978-0-20-163361-5', 'available': False},
        {'id': 4, 'title': 'The Pragmatic Programmer', 'author': 'Hunt & Thomas', 'isbn': '978-0-13-595705-9', 'available': True},
        {'id': 5, 'title': 'Structure and Interpretation of Computer Programs', 'author': 'Abelson & Sussman', 'isbn': '978-0-26-251087-5', 'available': True},
    ]

    @app.route('/health')
    def health():
        return jsonify({'status': 'ok', 'service': 'library-backend'})

    @app.route('/api/books', methods=['GET'])
    def get_books():
        available = request.args.get('available')
        books = BOOKS
        if available is not None:
            books = [b for b in books if b['available'] == (available.lower() == 'true')]
        return jsonify({'books': books, 'total': len(books)})

    @app.route('/api/books/<int:book_id>', methods=['GET'])
    def get_book(book_id):
        book = next((b for b in BOOKS if b['id'] == book_id), None)
        if not book:
            return jsonify({'error': 'Book not found'}), 404
        return jsonify(book)

    @app.route('/api/books/search', methods=['GET'])
    def search_books():
        query = request.args.get('q', '').lower()
        results = [
            b for b in BOOKS
            if query in b['title'].lower() or query in b['author'].lower()
        ]
        return jsonify({'books': results, 'total': len(results)})

    return app


if __name__ == '__main__':
    app = create_app()
    app.run(host='0.0.0.0', port=5000, debug=False)
