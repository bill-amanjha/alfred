.PHONY: app debug run test install clean

app:            ## Release build of build/Alfred.app
	scripts/bundle.sh release

debug:          ## Debug build of build/Alfred.app
	scripts/bundle.sh debug

run: debug      ## Build (debug) and relaunch
	-pkill -x Alfred
	open build/Alfred.app

test:
	swift test

install: app    ## Copy to /Applications (needed for Launch at Login)
	-pkill -x Alfred
	rm -rf /Applications/Alfred.app
	cp -R build/Alfred.app /Applications/
	open /Applications/Alfred.app

clean:
	rm -rf .build build
