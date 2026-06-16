import React, { useEffect, useState } from 'react';

const styles = {
  container: { fontFamily: 'Arial, sans-serif', maxWidth: 960, margin: '0 auto', padding: 24 },
  header: { background: '#2c3e50', color: '#fff', padding: '16px 24px', borderRadius: 8, marginBottom: 24 },
  title: { margin: 0, fontSize: 24 },
  subtitle: { margin: '4px 0 0', fontSize: 14, opacity: 0.85 },
  tabs: { display: 'flex', gap: 8, marginBottom: 20 },
  tab: (active) => ({
    padding: '8px 20px', borderRadius: 6, cursor: 'pointer', border: 'none', fontSize: 14,
    background: active ? '#2c3e50' : '#ecf0f1', color: active ? '#fff' : '#2c3e50',
  }),
  table: { width: '100%', borderCollapse: 'collapse', background: '#fff', borderRadius: 8, overflow: 'hidden', boxShadow: '0 1px 3px rgba(0,0,0,0.1)' },
  th: { background: '#2c3e50', color: '#fff', padding: '12px 16px', textAlign: 'left', fontSize: 13 },
  td: { padding: '12px 16px', borderBottom: '1px solid #ecf0f1', fontSize: 14 },
  badge: { display: 'inline-block', padding: '2px 10px', borderRadius: 12, fontSize: 12, background: '#e8f4fd', color: '#1a5276' },
  loading: { textAlign: 'center', padding: 48, color: '#7f8c8d' },
  error: { background: '#fde8e8', color: '#c0392b', padding: 16, borderRadius: 8 },
};

export default function App() {
  const [tab, setTab] = useState('students');
  const [students, setStudents] = useState([]);
  const [courses, setCourses] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);

  useEffect(() => {
    setLoading(true);
    setError(null);
    const endpoint = tab === 'students' ? '/api/students/' : '/api/courses/';
    fetch(endpoint)
      .then((r) => r.json())
      .then((data) => {
        if (tab === 'students') setStudents(data.students);
        else setCourses(data.courses);
      })
      .catch(() => setError('Could not load data. Is the backend running?'))
      .finally(() => setLoading(false));
  }, [tab]);

  return (
    <div style={styles.container}>
      <div style={styles.header}>
        <h1 style={styles.title}>Student Portal</h1>
        <p style={styles.subtitle}>University Information System</p>
      </div>

      <div style={styles.tabs}>
        <button style={styles.tab(tab === 'students')} onClick={() => setTab('students')}>Students</button>
        <button style={styles.tab(tab === 'courses')} onClick={() => setTab('courses')}>Courses</button>
      </div>

      {loading && <p style={styles.loading}>Loading...</p>}
      {error && <p style={styles.error}>{error}</p>}

      {!loading && !error && tab === 'students' && (
        <table style={styles.table}>
          <thead>
            <tr>
              <th style={styles.th}>Student ID</th>
              <th style={styles.th}>Name</th>
              <th style={styles.th}>Department</th>
              <th style={styles.th}>Year</th>
              <th style={styles.th}>GPA</th>
            </tr>
          </thead>
          <tbody>
            {students.map((s) => (
              <tr key={s.id}>
                <td style={styles.td}><span style={styles.badge}>{s.student_id}</span></td>
                <td style={styles.td}>{s.name}</td>
                <td style={styles.td}>{s.department}</td>
                <td style={styles.td}>Year {s.year}</td>
                <td style={styles.td}>{s.gpa}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      {!loading && !error && tab === 'courses' && (
        <table style={styles.table}>
          <thead>
            <tr>
              <th style={styles.th}>Code</th>
              <th style={styles.th}>Title</th>
              <th style={styles.th}>Credits</th>
              <th style={styles.th}>Instructor</th>
            </tr>
          </thead>
          <tbody>
            {courses.map((c) => (
              <tr key={c.id}>
                <td style={styles.td}><span style={styles.badge}>{c.code}</span></td>
                <td style={styles.td}>{c.title}</td>
                <td style={styles.td}>{c.credits}</td>
                <td style={styles.td}>{c.instructor}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}
