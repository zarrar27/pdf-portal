# Who may use these roles: only the ECS tasks service
data "aws_iam_policy_document" "ecs_tasks_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# --- Task execution role: used by the ECS agent (pull images, write logs) ---
resource "aws_iam_role" "execution" {
  name               = "${var.project}-ecs-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_assume.json
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# --- Task role: used by our application code (read the PDFs) ---
resource "aws_iam_role" "task" {
  name               = "${var.project}-ecs-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_assume.json
}

data "aws_iam_policy_document" "read_pdfs" {
  statement {
    sid       = "ListThePdfBucket"
    actions   = ["s3:ListBucket"]
    resources = [data.aws_s3_bucket.pdfs.arn]
  }

  statement {
    sid       = "ReadPdfObjects"
    actions   = ["s3:GetObject"]
    resources = ["${data.aws_s3_bucket.pdfs.arn}/pdfs/*"]
  }
}

resource "aws_iam_role_policy" "task_read_pdfs" {
  name   = "read-pdfs"
  role   = aws_iam_role.task.id
  policy = data.aws_iam_policy_document.read_pdfs.json
}
