ACME ?= acme
PYTHON ?= python3
PRG := build/omegaterm.prg
BOOK := build/OMEGA.BOOK
.PHONY: all ultimate-native disk test clean
all ultimate-native: $(PRG)

$(PRG): $(wildcard source/*.asm) Makefile LICENSE
	mkdir -p build
	$(ACME) -f cbm -I source -l build/omegaterm.sym -r build/omegaterm.lst -o $@ source/omegaterm.asm

$(BOOK): directory/boards.csv tools/catalog.py
	mkdir -p build
	$(PYTHON) tools/catalog.py

disk: $(PRG) $(BOOK)
	$(PYTHON) tools/disk.py

# A fresh checkout contains the PRG but omits the assembler's symbol file.
build/omegaterm.sym: $(PRG)
	@test -f $@ || $(MAKE) -B $(PRG)

test: build/omegaterm.sym disk
	$(PYTHON) -m unittest discover -s tests -v

clean:
	rm -f $(PRG) $(BOOK) build/omegaterm.d64 build/omegaterm.sym build/omegaterm.lst
