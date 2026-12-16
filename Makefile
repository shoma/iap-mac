.PHONY: build test run app clean

build:
	swift build --product IAPMac

test:
	swift run IAPMacTestsRunner

run:
	swift run IAPMac

app:
	chmod +x scripts/build-app.sh
	./scripts/build-app.sh

clean:
	swift package clean
	rm -rf dist
