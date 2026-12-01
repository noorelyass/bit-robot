APP := build/Build/Products/Debug/Robot.app
RELEASE_APP := build/Build/Products/Release/Robot.app

.PHONY: project build run release install test logs clean

project:
	xcodegen generate

build: project
	xcodebuild -project Robot.xcodeproj -scheme Robot -configuration Debug \
		-derivedDataPath build -quiet build

run: build
	-pkill -x Robot
	open "$(APP)"

release: project
	xcodebuild -project Robot.xcodeproj -scheme Robot -configuration Release \
		-derivedDataPath build -quiet build

# Copies a Release build to /Applications so "launch at login" points at a stable path.
install: release
	-pkill -x Robot
	rm -rf /Applications/Robot.app
	cp -R "$(RELEASE_APP)" /Applications/
	open /Applications/Robot.app

test:
	swift test --package-path Packages/RobotKit

logs:
	/usr/bin/log stream --predicate 'subsystem == "com.noorelyass.robot"' --level debug

clean:
	rm -rf build Robot.xcodeproj Packages/RobotKit/.build
