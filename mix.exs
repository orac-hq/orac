defmodule Orac.MixProject do
  use Mix.Project

  def project do
    [
      app: :orac,
      version: "0.1.3",
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      releases: releases(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Orac.Application, []},
      extra_applications: [:logger, :runtime_tools, :inets]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:phoenix, "~> 1.8.15"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.0"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      {:jason, "~> 1.2"},
      {:bandit, "~> 1.5"},
      {:thousand_island, "~> 1.6"},
      {:mint_web_socket, "~> 1.0"}
    ]
  end

  # `bin/devbin build` puts this release into one file.
  defp releases do
    [
      orac: [
        include_executables_for: [:unix],
        steps: [&make_assets/1, :assemble, &name_assets/1, &name_others/1]
      ]
    ]
  end

  defp make_assets(release) do
    Mix.Task.run("tailwind", ["orac", "--minify"])
    Mix.Task.run("esbuild", ["orac", "--minify"])
    release
  end

  # In the release, each file for the browser gets a second name with its checksum. So a browser never keeps an old one,
  # and priv/static stays as it is.
  defp name_assets(release) do
    static = Path.join([release.path, "lib", "orac-#{release.version}", "priv", "static"])
    Mix.Task.run("phx.digest", [static, "--no-compile"])
    release
  end

  # The release has the work of others in it, and their licences ask for their names and their texts.
  #
  # GitHub's Dependabot reads this file as a text. It looks for each script that is named here with a plain path, and it looks in
  # the wrong folder when the folder of this file stands behind that path. So the path is joined first.
  defp name_others(release) do
    Code.require_file(Path.join(__DIR__, "packaging/third_party.exs"))
    File.write!(Path.join(release.path, "THIRD-PARTY.md"), ThirdParty.text(release))
    release
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "assets.setup", "assets.build"],
      "assets.setup": ["tailwind.install --if-missing", "esbuild.install --if-missing"],
      "assets.build": ["compile", "tailwind orac", "esbuild orac"],
      precommit: [
        "compile --warnings-as-errors",
        "deps.unlock --unused",
        "orac.docs",
        "format",
        "test"
      ]
    ]
  end
end
