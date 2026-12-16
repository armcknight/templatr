# The project's Makefile. Each component's targets are in its directory's
# component.mk, such as server/component.mk or apple/component.mk, which this
# file includes. Their Makefile fragments come from armcknight/templatr at
# TEMPLATES_TAG: each is downloaded on first use, and `make templates-update`
# downloads them again, as after changing the tag.
#
# Commands are namespaced: `make server deploy` runs the server-deploy target,
# and `make apple ios test` runs apple-ios-test. The direct form, `make
# server-deploy`, works too. `make help` lists them.
#
# `make init` installs the tools: the root Brewfile's, then each component's
# from its directory's Brewfile, as `make server init` does for one.

TEMPLATES_TAG = {{templates.tag}}
TEMPLATES_MAKE = .templatr/make

# Each component.mk adds its namespace, such as server, the fragments it
# includes, and the target that installs its tools, such as server-init.
NAMESPACES :=
TEMPLATES_FRAGMENTS :=
INITS :=

.DEFAULT_GOAL = help
.PHONY: help templates-update

include $(sort $(wildcard */component.mk))

# `make <namespace> <command>` runs `<namespace>-<command>`, and the words after
# the namespace do nothing by themselves. A command can be more than one word,
# joined with dashes: `make apple ios test` runs `apple-ios-test`. A namespace
# with no command lists the targets.
ifneq ($(filter $(firstword $(MAKECMDGOALS)),$(NAMESPACES)),)
NS  := $(firstword $(MAKECMDGOALS))
EMPTY :=
SPACE := $(EMPTY) $(EMPTY)
CMD := $(subst $(SPACE),-,$(strip $(wordlist 2,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))))
.PHONY: $(NS)
$(NS):
	@$(MAKE) --no-print-directory $(if $(strip $(CMD)),$(NS)-$(CMD),help)
%:
	@:
endif

$(TEMPLATES_MAKE)/%.mk:
	mkdir -p $(@D)
	curl -fsSL https://raw.githubusercontent.com/armcknight/templatr/$(TEMPLATES_TAG)/make/$*.mk -o $@

## help: list these targets
help:
	@awk '/^## /{ t = substr($$0, 4); c = index(t, ":"); printf "  make %-28s %s\n", substr(t, 1, c - 1), substr(t, c + 2) }' $(filter-out $(TEMPLATES_MAKE)/%,$(MAKEFILE_LIST))

## templates-update: download the Makefile fragments again at TEMPLATES_TAG
templates-update:
	rm -rf $(TEMPLATES_MAKE)
	$(if $(strip $(TEMPLATES_FRAGMENTS)),$(MAKE) $(TEMPLATES_FRAGMENTS))

# init is read only when no namespace is in play. For `make cli init`, the
# words after the namespace are goals too, and the rule above does nothing for
# a word only when it has no rule of its own. A root target of the project's
# own whose name is also a command's needs the same guard.
#
# Homebrew refuses to load formulae and casks from an untrusted tap, and `brew
# bundle` stops at the first one without installing anything, so the Brewfile's
# taps are trusted first. INITS is read when the recipe runs, so a target added
# to it after this rule, as by the project's own Makefile, runs too.
ifeq ($(filter $(firstword $(MAKECMDGOALS)),$(NAMESPACES)),)
.PHONY: init
## init: install the tools: the root Brewfile's, then each component's with its init
init:
	@command -v brew >/dev/null 2>&1 || { echo "Homebrew is required: https://brew.sh" >&2; exit 1; }
	@if [ -f Brewfile ]; then \
		for tap in $$(sed -n 's/^tap "\([^"]*\)".*/\1/p' Brewfile); do brew trust --tap "$$tap" || exit 1; done; \
		brew bundle --file=Brewfile || exit 1; \
	fi
	@$(if $(strip $(INITS)),$(MAKE) --no-print-directory $(INITS),:)
endif
