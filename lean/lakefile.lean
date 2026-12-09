import Lake
open Lake DSL

-- Dış kütüphane yok: yalnızca Lean çekirdeği. (Karar K-02)
package fistik

lean_lib Fistik where
  roots := #[`Fistik]

-- Kanıtlar: `lake build` bunları da derler. Kanıt geçmezse derleme başarısız olur.
@[default_target]
lean_lib Kanitlar where
  roots := #[`Fistik.Kanitlar]

@[default_target]
lean_exe fistik where
  root := `Main
