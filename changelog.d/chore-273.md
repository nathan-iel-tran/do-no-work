Test fakes for gh, claude, wget and addcomment in the chief-answer and e2e fixtures use stub_install, so macOS CI no longer leaks kernel memory on every `#!` exec of them.
