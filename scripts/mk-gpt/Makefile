.PHONY: clean out board

out: board
	gcc mk_gpt.c crc.c -Werror -luuid -lxml2 -lm -I /usr/include/libxml2 -o ../mk_gpt
	gcc mk_sector_gpt.c crc.c -Werror -luuid -lxml2 -lm -I /usr/include/libxml2 -o ../mk_sector_gpt

board:
	bash ./build_board_mk_sector_gpt.sh

clean:
	rm -f ../mk_gpt ../mk_sector_gpt ../update_gpt.aarch64
	rm -rf .board-build
