! Multiplies two matrices of a size chosen while running
program matrix
  implicit none
  real, allocatable :: a(:, :), b(:, :), c(:, :)
  integer :: n = 3, i, j

  allocate(a(n, n), b(n, n), c(n, n))
  do j = 1, n
    do i = 1, n
      a(i, j) = i + j
      b(i, j) = merge(2.0, 0.0, i == j)
    end do
  end do

  call multiply(a, b, c)
  do i = 1, n
    print '(3F8.2)', (c(i, j), j = 1, n)
  end do
  print *, "sum:", sum(c)

contains

  subroutine multiply(x, y, z)
    real, intent(in) :: x(:, :), y(:, :)
    real, intent(out) :: z(:, :)
    integer :: i, j, k

    z = 0
    do j = 1, size(y, 2)
      do k = 1, size(x, 2)
        do i = 1, size(x, 1)
          z(i, j) = z(i, j) + x(i, k) * y(k, j)
        end do
      end do
    end do
  end subroutine multiply
end program matrix
