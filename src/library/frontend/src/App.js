import React, { useEffect, useState } from 'react';

const styles = {
  container: { fontFamily: 'Arial, sans-serif', maxWidth: 900, margin: '0 auto', padding: 24 },
  header: { background: '#1a73e8', color: '#fff', padding: '16px 24px', borderRadius: 8, marginBottom: 24 },
  title: { margin: 0, fontSize: 24 },
  subtitle: { margin: '4px 0 0', fontSize: 14, opacity: 0.85 },
  grid: { display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(260px, 1fr))', gap: 16 },
  card: { border: '1px solid #e0e0e0', borderRadius: 8, padding: 16, background: '#fff', boxShadow: '0 1px 3px rgba(0,0,0,0.1)' },
  badge: (available) => ({
    display: 'inline-block', padding: '2px 10px', borderRadius: 12, fontSize: 12,
    background: available ? '#e6f4ea' : '#fce8e6',
    color: available ? '#137333' : '#c5221f',
  }),
  bookTitle: { margin: '0 0 4px', fontSize: 16, fontWeight: 600 },
  author: { margin: '0 0 8px', color: '#5f6368', fontSize: 14 },
  isbn: { margin: 0, color: '#9aa0a6', fontSize: 12 },
  search: { width: '100%', padding: '10px 14px', fontSize: 16, border: '1px solid #dadce0', borderRadius: 8, marginBottom: 20, boxSizing: 'border-box' },
  loading: { textAlign: 'center', padding: 48, color: '#5f6368' },
  error: { background: '#fce8e6', color: '#c5221f', padding: 16, borderRadius: 8 },
};

export default function App() {
  const [books, setBooks] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [search, setSearch] = useState('');

  useEffect(() => {
    fetch('/api/books')
      .then((r) => r.json())
      .then((data) => setBooks(data.books))
      .catch(() => setError('Could not load books. Is the backend running?'))
      .finally(() => setLoading(false));
  }, []);

  const filtered = books.filter(
    (b) =>
      b.title.toLowerCase().includes(search.toLowerCase()) ||
      b.author.toLowerCase().includes(search.toLowerCase())
  );

  return (
    <div style={styles.container}>
      <div style={styles.header}>
        <h1 style={styles.title}>University Library</h1>
        <p style={styles.subtitle}>Browse and search the book catalog</p>
      </div>

      <input
        style={styles.search}
        placeholder="Search by title or author..."
        value={search}
        onChange={(e) => setSearch(e.target.value)}
      />

      {loading && <p style={styles.loading}>Loading catalog...</p>}
      {error && <p style={styles.error}>{error}</p>}

      {!loading && !error && (
        <div style={styles.grid}>
          {filtered.map((book) => (
            <div key={book.id} style={styles.card}>
              <h3 style={styles.bookTitle}>{book.title}</h3>
              <p style={styles.author}>{book.author}</p>
              <p style={styles.isbn}>{book.isbn}</p>
              <span style={styles.badge(book.available)}>
                {book.available ? 'Available' : 'Checked Out'}
              </span>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
