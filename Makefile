PYTHON ?= python3
ZIP ?= dist/SkinChangerPlus.zip

CATALOGUE := r6/tweaks/skinchangerplus_record_names.yaml
SOURCES := r6/tweaks/skinchangerplus.yaml \
           r6/tweaks/^skinchangerplus_records.yaml \
           r6/tweaks/^skinchangerplus_records_ep1.yaml \
           r6/tweaks/_skinchangerplus_iconic.yaml \
           r6/tweaks/_skinchangerplus_iconic_ep1.yaml \
           r6/tweaks/_skinchangerplus_secret_looks.yaml

.DEFAULT_GOAL := package
.PHONY: all build catalogue package clean
all build: package

catalogue: $(CATALOGUE)

$(CATALOGUE): tools/generate-skin-name-catalogue.py $(SOURCES)
	$(PYTHON) tools/generate-skin-name-catalogue.py

package: catalogue
	$(PYTHON) tools/package-mod.py "$(ZIP)"

clean:
	rm -f "$(CATALOGUE)" "$(ZIP)"
