import MathlibSlim

example : Nat.Prime 7 := by decide

example (x y : ℤ) : (x + y)^2 = x^2 + 2*x*y + y^2 := by ring

example (x : ℤ) (h : 2*x + 1 ≤ 9) : x ≤ 4 := by linarith

example : (2 : ℤ)^10 = 1024 := by norm_num
