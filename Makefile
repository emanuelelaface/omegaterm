ACME ?= acme
PYTHON ?= python3
PRG := build/omegaterm.prg
SYMBOLS := .obj/omegaterm.sym
.PHONY: all ultimate-native disk desktop release test clean
all: disk
ultimate-native: $(PRG)

$(PRG): $(wildcard source/*.asm) Makefile LICENSE
	mkdir -p build .obj
	$(ACME) -f cbm -I source -l $(SYMBOLS) -r .obj/omegaterm.lst -o $@ source/omegaterm.asm

disk: $(PRG) directory/boards.csv tools/catalog.py tools/disk.py
	$(PYTHON) tools/disk.py

# Each desktop target is a portable application including its Electron runtime.
desktop:
	cd desktop && npm ci --ignore-scripts --no-audit --no-fund && npm test
	$(PYTHON) tools/desktop.py

release: disk desktop

# A fresh checkout contains the PRG but omits the assembler's symbol file.
$(SYMBOLS): $(PRG)
	@test -f $@ || $(MAKE) -B $(PRG)

test: $(SYMBOLS) disk
	$(PYTHON) -m unittest discover -s tests -v

clean:
	rm -f $(PRG) build/omegaterm.d64 $(SYMBOLS) .obj/omegaterm.lst
