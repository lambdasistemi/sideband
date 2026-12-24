module Sideband.HelpSpec (spec) where

import Data.List (isPrefixOf)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import System.Environment (getEnvironment)
import System.Exit (ExitCode (..))
import System.Process
    ( CreateProcess (env)
    , proc
    , readCreateProcessWithExitCode
    )
import Test.Hspec

spec :: Spec
spec = describe "tg --help" $
    it "is printed where the locale has no UTF-8" $ do
        -- what comes back is UTF-8, whatever this test itself runs under
        setLocaleEncoding utf8
        parent <- getEnvironment
        let locale (name, _) = name == "LANG" || "LC_" `isPrefixOf` name
            ascii = ("LANG", "C") : filter (not . locale) parent
        (code, out, err) <-
            readCreateProcessWithExitCode
                (proc "tg" ["--help"]){env = Just ascii}
                ""
        (code, err) `shouldBe` (ExitSuccess, "")
        out `shouldContain` "inbox"
