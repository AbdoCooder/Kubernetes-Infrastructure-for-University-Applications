from django.urls import path
from portal import views

urlpatterns = [
    path('health/', views.health),
    path('api/students/', views.StudentListView.as_view()),
    path('api/students/<int:pk>/', views.StudentDetailView.as_view()),
    path('api/courses/', views.CourseListView.as_view()),
]
