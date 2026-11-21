.PHONY: build run test probe install package clean

build:
	./build.sh

run: build
	open dist/BoseBuddy.app

# Unit tests; no hardware needed.
test:
	swift test

# Read-only capture of every function the connected headphones answer.
probe:
	swift run -c release bose-probe dump --out docs/devices/probe-$$(date +%s).json

install: build
	rm -rf /Applications/BoseBuddy.app
	cp -R dist/BoseBuddy.app /Applications/BoseBuddy.app
	open /Applications/BoseBuddy.app

package:
	./package.sh

clean:
	rm -rf dist .build
