.PHONY: app install test package clean

# Build and sign dist/Minimal X.app
app:
	./scripts/bundle.sh

# Build and install into /Applications (or ~/Applications)
install:
	./scripts/install.sh

# Run the unit and WebKit integration tests
test:
	swift test

# Build a release zip and checksum in dist/
package:
	./scripts/package.sh

clean:
	rm -rf .build dist
