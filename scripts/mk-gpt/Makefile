.PHONY: clean out board host

out: host board

host:
	gcc mk_gpt.c crc.c -Werror -luuid -lxml2 -lm -I /usr/include/libxml2 -o ../mk_gpt
	gcc mk_sector_gpt.c crc.c -Werror -luuid -lxml2 -lm -I /usr/include/libxml2 -o ../mk_sector_gpt

board:
	@if [ -x ../update_gpt.aarch64 ]; then \
		echo "use prebuilt ../update_gpt.aarch64"; \
	else \
		bash ./build_board_mk_sector_gpt.sh; \
	fi

clean:
	rm -f ../mk_gpt ../mk_sector_gpt ../update_gpt.aarch64
	rm -rf .board-build
