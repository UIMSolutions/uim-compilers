! Procedures that change their arguments
program sorting
  implicit none
  integer :: values(8) = [42, 7, 19, 3, 88, 1, 56, 23]

  print '(A, 8I4)', "before:", values
  call sort(values)
  print '(A, 8I4)', "after: ", values

contains

  subroutine sort(a)
    integer, intent(inout) :: a(:)
    integer :: i, j

    do i = 2, size(a)
      do j = i, 2, -1
        if (a(j - 1) <= a(j)) exit
        call swap(a(j - 1), a(j))
      end do
    end do
  end subroutine sort

  subroutine swap(x, y)
    integer, intent(inout) :: x, y
    integer :: old

    old = x
    x = y
    y = old
  end subroutine swap
end program sorting
