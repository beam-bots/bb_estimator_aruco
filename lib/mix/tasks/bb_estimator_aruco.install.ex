# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.BbEstimatorAruco.Install do
    @shortdoc "Installs BB.Estimator.ArUco into a project"
    @moduledoc """
    #{@shortdoc}

    The estimator nests inside a camera sensor, and the installer can't tell
    which camera you want it in, so it prints a snippet to paste into the
    topology rather than editing it.

    ## Example

    ```bash
    mix igniter.install bb_estimator_aruco
    ```
    """

    use Igniter.Mix.Task

    @impl Igniter.Mix.Task
    def info(_argv, _parent), do: %Igniter.Mix.Task.Info{}

    @impl Igniter.Mix.Task
    def igniter(igniter), do: Igniter.add_notice(igniter, notice())

    defp notice do
      """
      bb_estimator_aruco: nest the estimator inside a camera sensor:

          sensor :camera, {BB.Camera.V4L, device: "/dev/video0"} do
            estimator :markers, {BB.Estimator.ArUco, dictionary: :dict_4x4_50}
          end

      Subscribers to [:sensor, <link>, :camera, :markers] receive a
      BB.Message.Vision.Fiducials for every frame the estimator examines.

      Print markers from the same dictionary:

          dictionary = BB.Estimator.ArUco.dictionary(:dict_4x4_50)
          Evision.ArUco.generateImageMarker(dictionary, 7, 400)
      """
    end
  end
else
  defmodule Mix.Tasks.BbEstimatorAruco.Install do
    @shortdoc "Installs BB.Estimator.ArUco into a project"
    @moduledoc false
    use Mix.Task

    def run(_argv) do
      Mix.shell().error("""
      The bb_estimator_aruco.install task requires igniter.

          mix igniter.install bb_estimator_aruco
      """)

      exit({:shutdown, 1})
    end
  end
end
