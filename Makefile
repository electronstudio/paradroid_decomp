SHELL := /bin/bash
.PHONY: all export assemble golden package verify lint check clean

all: check

export:
	tools/build.sh export

assemble:
	tools/build.sh assemble

golden:
	tools/build.sh golden

package:
	tools/build.sh package

verify:
	tools/build.sh verify

lint:
	tools/build.sh lint

check:
	tools/build.sh check

clean:
	tools/build.sh clean
