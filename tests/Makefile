.PHONY: test clean
test: clean
	mkdir -p /tmp/airbanner7_tests
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -I../src/banner ../src/banner/banner_core.c test_banner_core.c -lm -o /tmp/airbanner7_tests/test_banner_core
	/tmp/airbanner7_tests/test_banner_core
clean:
	rm -rf /tmp/airbanner7_tests
