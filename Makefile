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
	@# A running copy would otherwise keep the old binary alive; open just re-activates it.
	-osascript -e 'quit app "BoseBuddy"' 2>/dev/null; sleep 1
	rm -rf /Applications/BoseBuddy.app
	cp -R dist/BoseBuddy.app /Applications/BoseBuddy.app
	open /Applications/BoseBuddy.app

package:
	./package.sh

clean:
	rm -rf dist .build
