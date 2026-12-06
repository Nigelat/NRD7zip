# Build the upstream 7-Zip command-line engine for the current Mac.
.PHONY: setup build-engine clean

setup build-engine:
	./scripts/build-7zip-macos.sh

clean:
	rm -rf build
