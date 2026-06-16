from django.http import JsonResponse
from rest_framework.views import APIView
from rest_framework.response import Response


STUDENTS = [
    {'id': 1, 'name': 'Alice Ben Salah', 'student_id': 'STU2024001', 'department': 'Computer Science', 'year': 3, 'gpa': 3.8},
    {'id': 2, 'name': 'Mohamed Cherif', 'student_id': 'STU2024002', 'department': 'Mathematics', 'year': 2, 'gpa': 3.5},
    {'id': 3, 'name': 'Fatima Zahra', 'student_id': 'STU2024003', 'department': 'Physics', 'year': 4, 'gpa': 3.9},
    {'id': 4, 'name': 'Youssef Amrani', 'student_id': 'STU2024004', 'department': 'Computer Science', 'year': 1, 'gpa': 3.2},
]

COURSES = [
    {'id': 1, 'code': 'CS301', 'title': 'Data Structures & Algorithms', 'credits': 3, 'instructor': 'Dr. Benali'},
    {'id': 2, 'code': 'CS401', 'title': 'Operating Systems', 'credits': 3, 'instructor': 'Dr. Mansouri'},
    {'id': 3, 'code': 'MATH201', 'title': 'Linear Algebra', 'credits': 3, 'instructor': 'Dr. Ouali'},
    {'id': 4, 'code': 'CS201', 'title': 'Web Development', 'credits': 3, 'instructor': 'Dr. Hamdi'},
]


def health(request):
    return JsonResponse({'status': 'ok', 'service': 'student-portal-backend'})


class StudentListView(APIView):
    def get(self, request):
        dept = request.query_params.get('department')
        students = STUDENTS
        if dept:
            students = [s for s in students if s['department'].lower() == dept.lower()]
        return Response({'students': students, 'total': len(students)})


class StudentDetailView(APIView):
    def get(self, request, pk):
        student = next((s for s in STUDENTS if s['id'] == pk), None)
        if not student:
            return Response({'error': 'Student not found'}, status=404)
        return Response(student)


class CourseListView(APIView):
    def get(self, request):
        return Response({'courses': COURSES, 'total': len(COURSES)})
