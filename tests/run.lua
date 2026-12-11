local assertions = dofile("tests/professions_window.lua")
assertions = assertions + dofile("tests/tabs.lua")
print(("UI regression tests: %d assertions passed"):format(assertions))
