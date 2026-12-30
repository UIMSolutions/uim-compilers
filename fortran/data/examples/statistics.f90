! A module with private data, used with ONLY and a new name
module statistics
  implicit none
  private
  public :: mean, moving_average, calls

  integer :: calls = 0

contains

  real function mean(x)
    real, intent(in) :: x(:)

    calls = calls + 1
    mean = sum(x) / size(x)
  end function mean

  subroutine moving_average(x, width, result)
    real, intent(in) :: x(:)
    integer, intent(in) :: width
    real, intent(out) :: result(:)
    integer :: i

    do i = 1, size(result)
      result(i) = mean(x(i:i + width - 1))
    end do
  end subroutine moving_average
end module statistics

program analysis
  use statistics, only: mean, smooth => moving_average, calls
  implicit none
  real :: table(2, 6), smoothed(4)
  integer :: i

  table(1, :) = [(real(i), i = 1, 6)]
  table(2, :) = table(1, 6:1:-1) ** 2

  print '(A, 6F7.2)', "first row: ", table(1, :)
  print '(A, 6F7.2)', "second row:", table(2, :)
  print '(A, F7.2)', "mean of the even columns:", mean(table(2, 2::2))
  call smooth(table(2, :), 3, smoothed)
  print '(A, 4F7.2)', "smoothed:  ", smoothed
  print '(I0, A)', calls, " calls"
end program analysis
