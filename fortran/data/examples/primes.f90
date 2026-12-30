! Sieve of Eratosthenes
program primes
  implicit none
  integer, parameter :: limit = 100
  logical :: is_prime(2:limit)
  integer :: i, j

  is_prime = .true.
  do i = 2, int(sqrt(real(limit)))
    if (.not. is_prime(i)) cycle
    do j = i * i, limit, i
      is_prime(j) = .false.
    end do
  end do

  do i = 2, limit
    if (is_prime(i)) write(*, '(I4)', advance='no') i
  end do
  write(*, *)
  print '(I0, A, I0)', count(is_prime), " primes up to ", limit
end program primes
