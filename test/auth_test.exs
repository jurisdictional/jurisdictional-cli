defmodule JurisdictionalCli.AuthTest do
  use ExUnit.Case, async: true

  @revoked ~s({"error":{"code":-32001,"message":"API key has been revoked","data":{"reason":"revoked"}}})
  @me ~s({"data":{"email":"ada@example.com","role":"admin"}})

  describe "a 401" do
    test "with no token says to sign in" do
      {code, _out, err} = invoke(["api", "GET", "/people/1"], respond(401, @revoked))

      assert code == 4
      assert err =~ "This route needs a token. Run jurisdictional login."
    end

    test "names the environment variable, and the login it hides" do
      home = signed_in_home()

      for args <- [["api", "GET", "/people/1"], ["tools"], ["tool", "get_coverage"]] do
        {code, out, err} =
          invoke(args, respond(401, @revoked),
            home: home,
            env: %{"JURISDICTIONAL_TOKEN" => "jur_secret_env"}
          )

        assert code == 4, inspect(args)
        assert err =~ "refused the token from JURISDICTIONAL_TOKEN in your environment"
        assert err =~ "API key has been revoked"
        assert err =~ "Unset JURISDICTIONAL_TOKEN to use jurisdictional login"
        refute out <> err =~ "jur_secret_env"
      end
    end

    test "names --token and the token file" do
      {4, _out, err} =
        invoke(["--token", "jur_secret_flag", "api", "GET", "/people/1"], respond(401, @revoked))

      assert err =~ "refused the token from --token"
      assert err =~ "Leave out --token, then run jurisdictional login."

      home = fresh_home()
      File.write!(Path.join(home, ".jurisdictional/token"), "jur_secret_file\n")
      {4, _out, err} = invoke(["api", "GET", "/people/1"], respond(401, @revoked), home: home)

      assert err =~ "refused the token from ~/.jurisdictional/token"
      refute err =~ "jur_secret"
    end

    test "on a sourcing route asks for the sourcing key" do
      {code, _out, err} = invoke(["sourcing", "next"], respond(401, @revoked))

      assert code == 4
      assert err =~ "sourcing key"
    end
  end

  describe "auth status" do
    test "names the account, the token in use and the ones it hides, never a token" do
      home = signed_in_home()
      File.write!(Path.join(home, ".jurisdictional/token"), "jur_secret_file\n")

      {code, out, err} =
        invoke(["auth", "status"], respond(200, @me),
          home: home,
          env: %{"JURISDICTIONAL_TOKEN" => "jur_secret_env"}
        )

      assert code == 0, err

      assert out == """
             Signed in as ada@example.com (admin)
             Using: JURISDICTIONAL_TOKEN in your environment
             Not used: jurisdictional login (~/.jurisdictional/credentials.json)
             Not used: ~/.jurisdictional/token
             """

      refute out <> err =~ "jur_secret"
    end

    test "uses the stored login when nothing overrides it" do
      {code, out, _err} =
        invoke(["auth", "status"], respond(200, @me), home: signed_in_home())

      assert code == 0
      assert out =~ "Using: jurisdictional login"
      refute out =~ "Not used"
    end

    test "exits 4 when the token is refused" do
      {code, out, err} =
        invoke(["auth", "status"], respond(401, @revoked),
          env: %{"JURISDICTIONAL_TOKEN" => "jur_secret_env"}
        )

      assert code == 4
      assert out == ""
      assert err =~ "refused the token from JURISDICTIONAL_TOKEN"
    end

    test "exits 4 without calling the server when there is no token" do
      {code, _out, err} = invoke(["auth", "status"], fn _bypass -> :ok end)

      assert code == 4
      assert err =~ "Not signed in. Run jurisdictional login."
    end

    test "rejects other arguments and --save" do
      assert {2, _out, err} = invoke(["auth"], fn _bypass -> :ok end)
      assert err =~ "usage: jurisdictional auth status"

      assert {2, _out, err} =
               invoke(["--save", "unused", "auth", "status"], fn _bypass -> :ok end)

      assert err =~ "does not take --save"
    end
  end

  defp respond(status, body) do
    fn bypass -> Bypass.expect(bypass, &Plug.Conn.resp(&1, status, body)) end
  end

  defp invoke(args, setup, opts \\ []) do
    bypass = Bypass.open()
    setup.(bypass)

    JurisdictionalCli.capture(
      ["--host", "http://127.0.0.1:#{bypass.port}" | args],
      home: opts[:home] || fresh_home(),
      now: ~U[2026-11-09 12:00:00Z],
      env: opts[:env] || %{}
    )
  end

  defp signed_in_home do
    home = fresh_home()

    File.write!(
      Path.join(home, ".jurisdictional/credentials.json"),
      Jason.encode!(%{"access_token" => "jur_secret_login"})
    )

    home
  end

  defp fresh_home do
    home = Path.join(System.tmp_dir!(), "jcli-auth-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(home, ".jurisdictional"))
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf!(home) end)
    home
  end
end
