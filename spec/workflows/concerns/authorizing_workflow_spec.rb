# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AuthorizingWorkflow do
  # Plain Ruby stand-ins keep these examples off the database: the module
  # only cares that Pundit gets the context's user and a policy to ask.
  let(:user_class) { Struct.new(:admin, keyword_init: true) { def admin? = admin } }
  let(:admin) { user_class.new(admin: true) }
  let(:member) { user_class.new(admin: false) }
  let(:record) { Object.new }

  let(:policy_class) do
    Class.new do
      attr_reader :user, :record

      def initialize(user, record)
        @user = user
        @record = record
      end

      def update? = user&.admin? == true

      def self.name = 'AdminOnlyPolicy'
    end
  end

  let(:scope_class) do
    Class.new do
      def initialize(user, scope)
        @user = user
        @scope = scope
      end

      def resolve = @user&.admin? ? @scope : @scope.first(1)
    end
  end

  def build_workflow(&call_body)
    Class.new do
      include AuthorizingWorkflow

      def self.name = 'TestAuthorizingWorkflow'

      define_method(:call, &call_body)
    end
  end

  describe 'inclusion' do
    it 'makes the class an Interactor' do
      expect(build_workflow { nil }.ancestors).to include(Interactor)
    end
  end

  describe '#authorize' do
    let(:workflow) do
      policy = policy_class
      build_workflow do
        context.authorized_record = authorize(context.record, :update?, policy_class: policy)
        context.after_authorize = true
      end
    end

    it 'returns the record and succeeds when the policy permits' do
      result = workflow.call(current_user: admin, record:)

      expect(result).to be_success
      expect(result.authorized_record).to be(record)
      expect(result.after_authorize).to be(true)
    end

    it 'fails the context and stops the workflow when the policy denies' do
      result = workflow.call(current_user: member, record:)

      expect(result).to be_failure
      expect(result.error).to be_a(Pundit::NotAuthorizedError)
      expect(result.messages).to eq([result.error.message])
      expect(result.after_authorize).to be_nil
    end

    it 'denies a missing current_user before asking the policy' do
      permissive = Class.new(policy_class) { def update? = true }
      open_workflow = build_workflow { authorize(context.record, :update?, policy_class: permissive) }

      result = open_workflow.call(record:)

      expect(result).to be_failure
      expect(result.messages).to eq(['Not authenticated'])
    end

    it 'raises Interactor::Failure from .call! when the policy denies' do
      expect { workflow.call!(current_user: member, record:) }.to raise_error(Interactor::Failure)
    end
  end

  describe '#policy_scope' do
    let(:workflow) do
      scope_klass = scope_class
      build_workflow do
        context.records = policy_scope(context.records, policy_scope_class: scope_klass)
      end
    end

    it 'resolves the scope for the context user' do
      expect(workflow.call(current_user: admin, records: [1, 2, 3]).records).to eq([1, 2, 3])
      expect(workflow.call(current_user: member, records: [1, 2, 3]).records).to eq([1])
    end

    it 'fails without resolving when the context carries no current_user' do
      result = workflow.call(records: [1, 2, 3])

      expect(result).to be_failure
      expect(result.records).to eq([1, 2, 3])
    end
  end

  describe '#pundit_user' do
    it 'can be overridden to authorize a different context key' do
      policy = policy_class
      workflow = build_workflow { authorize(context.record, :update?, policy_class: policy) }
      workflow.define_method(:pundit_user) { context.actor }

      expect(workflow.call(actor: admin, record:)).to be_success
      expect(workflow.call(current_user: admin, actor: member, record:)).to be_failure
    end
  end

  describe '.verify_authorized' do
    it 'raises when the workflow finishes without calling authorize' do
      workflow = build_workflow { context.done = true }
      workflow.verify_authorized

      expect { workflow.call(current_user: admin) }.to raise_error(Pundit::AuthorizationNotPerformedError)
    end

    it 'raises when a denial was rescued inside #call' do
      policy = policy_class
      workflow = build_workflow do
        begin
          authorize(context.record, :update?, policy_class: policy)
        rescue StandardError
          nil
        end
        context.side_effect = true
      end
      workflow.verify_authorized

      expect { workflow.call(current_user: member, record:) }
        .to raise_error(Pundit::NotAuthorizedError, %r{denial was rescued})
    end

    it 'passes when authorize ran' do
      policy = policy_class
      workflow = build_workflow { authorize(context.record, :update?, policy_class: policy) }
      workflow.verify_authorized

      expect(workflow.call(current_user: admin, record:)).to be_success
    end
  end

  describe '.verify_policy_scoped' do
    it 'raises when the workflow finishes without calling policy_scope' do
      workflow = build_workflow { context.done = true }
      workflow.verify_policy_scoped

      expect { workflow.call(current_user: admin) }.to raise_error(Pundit::PolicyScopingNotPerformedError)
    end

    it 'passes when policy_scope ran' do
      scope_klass = scope_class
      workflow = build_workflow { policy_scope([1], policy_scope_class: scope_klass) }
      workflow.verify_policy_scoped

      expect(workflow.call(current_user: admin)).to be_success
    end
  end
end
