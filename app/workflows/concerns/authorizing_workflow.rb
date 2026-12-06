# frozen_string_literal: true

# Pundit checks for Interactor workflows.
#
# Controllers get Pundit through Pundit::Authorization, but that module leans
# on controller state (current_user, action_name, after_action), so it can't
# be included in an Interactor. This module wraps Pundit's stateless API
# (Pundit.authorize / Pundit.policy_scope!) and reads the acting user from the
# workflow's context instead.
#
#   class UpdateAccountWorkflow
#     include AuthorizingWorkflow
#
#     verify_authorized
#
#     def call
#       account = authorize(context.account, :update?)
#       ...
#     end
#   end
#
#   UpdateAccountWorkflow.call(current_user:, account:)
#
# A denied check fails the context rather than raising, the same way every
# other workflow reports errors, so callers keep checking result.success?.
# `.call!` still raises (Interactor::Failure), as with any failed workflow.
#
# A context without a user is denied before any policy runs. Controllers sit
# behind authenticate_user!, but workflows also start from jobs and the
# console, and a policy written as `user&.admin? || record.public?` would
# otherwise let an anonymous caller through.
#
# `verify_authorized` and `verify_policy_scoped` are the workflow equivalent
# of Pundit's "ensuring policies and scopes are used":
# https://github.com/varvet/pundit?tab=readme-ov-file#ensuring-policies-and-scopes-are-used
# Like Pundit's after_action, they catch a developer forgetting the check; they
# don't enforce anything. They run after #call's side effects, and Interactor
# runs after hooks in reverse order of declaration. On an organizer they
# always raise, because each child workflow tracks its own checks.
module AuthorizingWorkflow
  def self.included(base)
    base.include Interactor unless base.ancestors.include?(Interactor)
    base.extend ClassMethods
  end

  module ClassMethods
    # Raise Pundit::AuthorizationNotPerformedError if the workflow finishes
    # without calling #authorize. Interactor skips after hooks once the
    # context has failed, so this only runs when a denial was rescued inside
    # #call (Interactor::Failure is a StandardError) - in that case it
    # re-raises Pundit::NotAuthorizedError rather than letting it pass.
    def verify_authorized
      after do
        raise Pundit::NotAuthorizedError, "denial was rescued in #{self.class}" if pundit_authorization_denied?
        raise Pundit::AuthorizationNotPerformedError, self.class unless pundit_policy_authorized?
      end
    end

    # Raise Pundit::PolicyScopingNotPerformedError if the workflow finishes
    # without calling #policy_scope.
    def verify_policy_scoped
      after do
        raise Pundit::PolicyScopingNotPerformedError, self.class unless pundit_policy_scoped?
      end
    end
  end

  # The user Pundit checks against. Override to read a different context key.
  def pundit_user
    context.current_user
  end

  # Unlike the controller helper, `query` is required: a workflow has no
  # action name to derive it from. Returns the record when permitted, and
  # fails the context (halting #call) when not.
  def authorize(record, query, policy_class: nil)
    @pundit_policy_authorized = true
    fail_unauthenticated! if pundit_user.nil?
    Pundit.authorize(pundit_user, record, query, policy_class:)
  rescue Pundit::NotAuthorizedError => e
    @pundit_authorization_denied = true
    context.fail!(messages: [e.message], error: e)
  end

  def policy_scope(scope, policy_scope_class: nil)
    @pundit_policy_scoped = true
    fail_unauthenticated! if pundit_user.nil?
    return policy_scope_class.new(pundit_user, scope).resolve if policy_scope_class

    Pundit.policy_scope!(pundit_user, scope)
  end

  def pundit_policy_authorized?
    @pundit_policy_authorized == true
  end

  def pundit_policy_scoped?
    @pundit_policy_scoped == true
  end

  def pundit_authorization_denied?
    @pundit_authorization_denied == true
  end

  private

  def fail_unauthenticated!
    @pundit_authorization_denied = true
    context.fail!(messages: ['Not authenticated'])
  end
end
