defmodule Orac.BuildTest do
  use ExUnit.Case, async: true

  alias Orac.Build

  test "success: the version is the one of the project" do
    assert Build.version() == Mix.Project.config()[:version]
  end
end
