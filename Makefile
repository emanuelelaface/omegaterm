ACME ?= acme
PYTHON ?= python3
PRG := build/omegaterm.prg
.PHONY: all ultimate-native test clean
all ultimate-native: $(PRG)

.INTERMEDIATE: build/catalog.inc
build/catalog.inc: directory/boards.csv tools/catalog.py
	mkdir -p build
	$(PYTHON) tools/catalog.py > $@

$(PRG): $(wildcard source/*.asm) Makefile LICENSE build/catalog.inc
	mkdir -p build
	$(ACME) -f cbm -I source -l build/omegaterm.sym -r build/omegaterm.lst -o $@ source/omegaterm.asm

# A fresh checkout contains the PRG but omits the assembler's symbol file.
build/omegaterm.sym: $(PRG)
	@test -f $@ || $(MAKE) -B $(PRG)

test: build/omegaterm.sym
	test -f build/omegaterm.d64 || $(MAKE) disk
	$(PYTHON) -m unittest discover -s tests -v

clean:
	rm -f build/catalog.inc build/omegaterm.prg build/omegaterm.sym build/omegaterm.lst

.PHONY: disk
disk: $(PRG)
	$(PYTHON) tools/disk.py
