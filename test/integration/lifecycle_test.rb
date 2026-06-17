# frozen_string_literal: true

require "test_helper"

class LifecycleTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "POST action enqueues a ContainerActionJob" do
    sign_in
    assert_enqueued_with(job: ContainerActionJob) do
      post container_action_path("blog-web-1", container_action: "restart")
    end
    assert_response :redirect
  end

  test "rejects an unknown action" do
    sign_in
    post container_action_path("blog-web-1", container_action: "delete")
    assert_response :bad_request
  end

  test "requires authentication" do
    post container_action_path("blog-web-1", container_action: "restart")
    assert_redirected_to new_session_path
  end

  test "job runs the docker action and writes a success ActionLog" do
    DockerClient::Fake.reset!
    assert_difference -> { ActionLog.count }, 1 do
      ContainerActionJob.perform_now(
        container_id: "blog-web-1", action: "stop",
        actor: "admin@kamal.test", target: "blog-web-a1b2c3d"
      )
    end

    log = ActionLog.recent.first
    assert_equal "stop", log.action
    assert_equal "success", log.result
    assert_equal "exited", DockerClient.build.container("blog-web-1").status
  end

  test "job records an error when the container is missing" do
    assert_raises(DockerClient::Error) do
      ContainerActionJob.perform_now(
        container_id: "ghost", action: "restart",
        actor: "admin@kamal.test", target: "ghost"
      )
    end
    assert_equal "error", ActionLog.recent.first.result
  end

  test "remove is an allowed action and enqueues a ContainerActionJob" do
    sign_in
    assert_enqueued_with(job: ContainerActionJob) do
      post container_action_path("blog-web-old", container_action: "remove")
    end
    assert_response :redirect
  end

  test "remove job removes the container and writes a success ActionLog" do
    DockerClient::Fake.reset!
    assert_difference -> { ActionLog.count }, 1 do
      ContainerActionJob.perform_now(
        container_id: "blog-web-old", action: "remove",
        actor: "admin@kamal.test", target: "blog-web-0ld9c0d"
      )
    end

    log = ActionLog.recent.first
    assert_equal "remove", log.action
    assert_equal "success", log.result
    assert_equal "Removed blog-web-0ld9c0d", log.detail
    assert_nil DockerClient.build.container("blog-web-old")
  end
end
