import type { TaskOffer, ReminderLineData } from "./agenda.ts";
import type { ConversationHandoff } from "./conversation-handoff.ts";
import type { ConversationReference } from "./activity.ts";
import type { ArtifactBlock } from "./artifact-document.ts";
import type { ProductAssistance } from "./product-assistance.ts";
import type { ConversationOperation } from "./conversation-operation.ts";
// Legacy web projection contract; no imports from server implementation.
export interface ArtifactVersion {
  workspace_id: string;
  artifact_id: string;
  version: number;
  title: string;
  notes: string;
  body: string;
  authored_by: string;
  origin: string;
  generator: string;
  provider: string | null;
  model: string | null;
  question_id: string | null;
  question_version: number | null;
  purpose?: string | null;
  blocks?: ArtifactBlock[] | null;
  contribution_id?: string | null;
  goal_id: string | null;
  goal_version: number | null;
  context_revision: number;
  created_at: string;
  reason: string;
}

export interface ArtifactSnapshot {
  artifacts: {
    id: string;
    current_draft_version: number;
    current_adoption_id: string | null;
  }[];
  artifactVersions: (ArtifactVersion & { outdated_reasons: string[] })[];
  artifactReviews: {
    id: string;
    artifact_id: string;
    artifact_version: number;
    previous_adoption_id: string | null;
    proposed_by: string;
    people: string[];
    created_at: string;
  }[];
  artifactApprovals: {
    id: string;
    review_id: string;
    person_id: string;
    access_revision: number;
    photo_revision?: number;
    created_at: string;
  }[];
  artifactAdoptions: {
    id: string;
    artifact_id: string;
    review_id: string;
    created_at: string;
  }[];
  artifactInformation: {
    artifact_id: string;
    artifact_version: number;
    information_id: string;
    information_version: number;
  }[];
  artifactSources: {
    artifact_id: string;
    artifact_version: number;
    source_id: string;
    explicitly_selected: boolean;
  }[];
}

export interface Candidate {
  uses: {
    information: { id: string; version: number; current: boolean }[];
    questions: { id: string; version: number; current: boolean }[];
    proposals: {
      id: string;
      status: "proposed" | "effective" | "superseded";
    }[];
  };
  id: string;
  interpretation_id: string;
  source_id: string;
  subject: string;
  content: string;
  classification: "descriptive" | "normative" | "uncertain" | "question";
  origin: string;
  qualification: string;
  context_revision: number;
  author_name: string;
  source_content: string;
  source_ids: string[];
  created_at: string;
}
export interface QuestionVersion {
  question_id: string;
  version: number;
  content: string;
  status: "open" | "answered";
  source_id: string;
  candidate_id: string | null;
  recorded_by: string;
  reason: string;
  answer_information_id: string | null;
  answer_information_version: number | null;
  created_at: string;
}
export interface Snapshot extends ArtifactSnapshot {
  reading?: import("./conversation-reading.ts").PersonalReading;
  joins?: { id: string; created_at: string; name: string }[];
  questions: (QuestionVersion & { id: string })[];
  questionHistory: QuestionVersion[];
  libraryDestinations?: { id: string; name: string }[];
  sources: {
    id: string;
    shared_message_id?: string | null;
    voice_message_id?: string | null;
    origin_workspace_id?: string | null;
    attachment_position?: number | null;
    withdrawn?: boolean;
    visibility_version?: number;
    can_manage_visibility?: boolean;
    favorite?: boolean;
    kind: "document" | "web";
    title: string;
    content: string;
    contributed_by: string;
    qualification: string;
    content_hash: string;
    created_at: string;
    document_id: string | null;
    document_version: number | null;
    previous_source_id: string | null;
    filename: string | null;
    url: string | null;
    provider: string | null;
    work_id: string | null;
    media_type?: string | null;
    processing_status?: string | null;
    processing_error?: string | null;
    extraction_id?: string | null;
    processing_history?: {
      id: string;
      attempt_id: string | null;
      actor_id: string | null;
      kind: string;
      error_code: string | null;
      created_at: string;
    }[];
    extraction_provider?: string | null;
    extraction_hash?: string | null;
    extracted_at?: string | null;
  }[];
  research: {
    id: string;
    requested_by: string;
    request_source_id: string;
    query: string;
    status: string;
    generation: number;
    error_code: string | null;
    created_at: string;
  }[];
  researchEvents: {
    work_id: string;
    generation: number;
    status: string;
    actor_id: string | null;
    detail: string | null;
    created_at: string;
  }[];
  workspace: {
    id: string;
    name: string;
    personal: boolean;
    can_delete?: boolean;
    personal_archive_id?: string | null;
    revision: number;
    context_revision: number;
    access_revision: number;
    photo_revision?: number;
    assistant_settings_revision?: number;
    has_linked_calendar?: boolean;
  };
  members: {
    user_id: string;
    name: string;
    active: boolean;
    contributes: boolean;
  }[];
  access: {
    id: string;
    holder_id: string;
    version: number;
    active: boolean;
    invitations: boolean;
    remove_members: boolean;
    change_access: boolean;
    protected: boolean;
    basis: string;
  }[];
  goals: {
    id: string;
    content: string;
    current_version: number;
    current_primary: boolean;
    established_by: string;
  }[];
  adherences: {
    goal_id: string;
    goal_version: number;
    user_id: string;
    created_at: string;
  }[];
  messages: {
    id: string;
    content: string;
    author_id: string | null;
    actor_kind: "human" | "miriam";
    purpose:
      | "conversation"
      | "workspace_introduction"
      | "workspace_welcome"
      | "workstream_event"
      | "goal_event"
      | "followup_reminder"
      | "task_offer";
    taskOffer?: TaskOffer | null;
    reminder?: ReminderLineData | null;
    citation_source_ids: string[];
    deleted?: boolean;
    quoteDeleted?: boolean;
    reply_to_source_id: string | null;
    quoteMessageId?: string | null;
    consultationReferences?: import("./private-consultation.ts").ConsultationRef[];
    workstream_focus: { workstreamId: string; version: number } | null;
    reference: ConversationReference | null;
    assistanceContext?: ProductAssistance | null;
    operationResult?: ConversationOperation | null;
    author_name: string;
    created_at: string;
    sequence: number;
  }[];
  candidates: Candidate[];
  handoffs?: ConversationHandoff[];
  information: {
    id: string;
    subject: string;
    current_version: number;
    content: string;
    qualification: string;
    accepted_by: string;
    candidate_id: string;
    created_at: string;
  }[];
  versions: {
    information_id: string;
    version: number;
    content: string;
    qualification: string;
    candidate_id: string;
    accepted_by_name: string;
    reason: string;
    created_at: string;
  }[];
  commitments: {
    id: string;
    candidate_id: string | null;
    content: string;
    people: string[];
    context_revision: number;
    adopted_at: string | null;
    status: "proposed" | "effective" | "superseded";
  }[];
  approvals: {
    proposal_id: string;
    person_id: string;
    context_revision: number;
    access_revision: number;
    photo_revision?: number;
  }[];
  interpretations: {
    explicitRequest?: boolean | null;
    requestDisplayName?: string | null;
    otherMemberTarget?: boolean | null;
    hasPublishedReply?: boolean | null;
    /** Human voice note explicitly addressed to the assistant; its transcript has a separate source ID. */
    requestMessageId?: string | null;
    id: string;
    source_id: string;
    status: string;
    error_code: string | null;
  }[];
  links?: import("./workspace-links.ts").WorkspaceLink[];
  invitations: {
    id: string;
    recipient_email: string;
    recipient_name?: string | null;
    revoked_at: string | null;
    accepted_at: string | null;
    expires_at: string;
    delivery_status?: string | null;
    delivery_error?: string | null;
  }[];
}
